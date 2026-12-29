require "test_helper"

class ProductionPlannerTest < ActiveSupport::TestCase
  # Esteira simplificada, passo 4: a Planilha de Produção é pela data de execução. Sem escolha, a véspera da entrega,
  # para qualquer corte; sem setores e sem aprontes.
  test "sem escolha, cada item entra na véspera da entrega, qualquer que seja o corte" do
    plan = ProductionPlanner.new(company: company, date: Date.new(2026, 10, 13)).call
    assert_equal [ Date.new(2026, 10, 14) ], plan.item_for("cenoura_ralada").breakdown.reject(&:via).map(&:delivery_date).uniq
    assert_equal [ Date.new(2026, 10, 14) ], plan.item_for("baroa_cubinhos").breakdown.map(&:delivery_date).uniq
    assert_empty plan.sectors
    assert_empty plan.aprontes
  end

  test "o dia escolhido na Programação leva o item para aquele dia de execução" do
    delivery = Date.new(2026, 10, 14)
    customer_id, quantity = ActsAsTenant.with_tenant(company) do
      line = OrderLine.joins(:product).where(products: { code: "baroa_cubinhos" }, delivery_date: delivery).where("quantity > 0").first
      line.update!(execution_date: delivery)
      [ line.order.customer_id, line.quantity ]
    end
    on_14 = ProductionPlanner.new(company: company, date: delivery).call.item_for("baroa_cubinhos")
    on_13 = ProductionPlanner.new(company: company, date: Date.new(2026, 10, 13)).call.item_for("baroa_cubinhos")
    assert_includes on_14.breakdown.map { |b| [ b.customer.id, b.delivery_date, b.quantity ] }, [ customer_id, delivery, quantity ]
    assert_not_includes on_13.to_h.fetch(:breakdown, []).map { |b| [ b.customer.id, b.delivery_date ] }, [ customer_id, delivery ]
  end

  test "o dia de execução pode ser qualquer dia da semana do pedido (segunda a domingo)" do
    line = ActsAsTenant.with_tenant(company) { OrderLine.where("quantity > 0").first }
    ActsAsTenant.with_tenant(company) do
      week = line.delivery_date.beginning_of_week
      assert_not line.update(execution_date: week + 7)
      assert line.update(execution_date: week)
      assert line.update(execution_date: week + 6)
    end
  end

  test "dá para adiantar 2 dias, mesmo caindo na semana anterior (R3.12)" do
    ActsAsTenant.with_tenant(company) do
      line = OrderLine.where("quantity > 0").first
      [ Date.new(2026, 10, 12), Date.new(2026, 10, 13) ].each do |delivery| # segunda e terça
        line.delivery_date = delivery
        assert line.tap { |l| l.execution_date = delivery - 2 }.valid?
      end
      line.delivery_date = Date.new(2026, 10, 12)
      line.execution_date = Date.new(2026, 10, 9)
      assert_not line.valid?
    end
  end

  test "in natura não entra na produção; as linhas in natura do dia somam a entrega do dia e a da antecedência" do
    ActsAsTenant.with_tenant(company) do
      order = Order.create!(customer: Customer.first, week_start: Date.new(2026, 11, 2))
      raw = Product.find_by!(product_group: "raw")
      [ 3, 4, 5 ].each { |day| order.lines.create!(product: raw, delivery_date: Date.new(2026, 11, day), quantity: 10, unit: "kg") }
    end

    planner = ProductionPlanner.new(company: company, date: Date.new(2026, 11, 3))
    assert_empty planner.call.items
    # 03/11 é entregue no dia; 04/11 conta para 03/11 pela antecedência de 1 dia; 05/11 é de outro dia.
    assert_equal [ Date.new(2026, 11, 3), Date.new(2026, 11, 4) ], planner.raw_lines.map(&:delivery_date).sort
  end

  test "breakdown guarda cliente e data de entrega" do
    plan = ProductionPlanner.new(company: company, date: Date.new(2026, 10, 13)).call
    assert_equal 4, plan.item_for("batata_cubos").quantity
    assert_equal %w[hbp], plan.item_for("batata_cubos").breakdown.map { |b| b.customer.code }
  end

  test "os planejadores carregam clientes e matérias-primas de uma vez, sem uma consulta por linha" do
    date = Date.new(2026, 10, 13)
    count_queries = lambda do |&block|
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { ActiveRecord::Base.uncached(&block) }
      queries
    end

    # 12: uma consulta a mais para as contagens de produto pronto (D39).
    assert_operator count_queries.call { PurchasePlanner.new(company: company).call }, :<=, 12
    assert_operator count_queries.call { ProductionPlanner.new(company: company, date: date).call }, :<=, 10
    assert_operator count_queries.call { ScheduleBuilder.new(company: company, date: date).call }, :<=, 8
  end

  # Batata em cubinhos de 13/10 (entrega 14/10): Bom Pastor 25 kg e Horizonte Norte 7 kg.
  def measure_batata_cubinhos(customer_code, measure)
    ActsAsTenant.with_tenant(company) do
      OrderLine.joins(:product, order: :customer)
               .where(products: { code: "batata_cubinhos" }, customers: { code: customer_code }, delivery_date: Date.new(2026, 10, 14))
               .update_all(measure: measure)
    end
  end

  test "medidas diferentes do mesmo produto são itens separados; a parte de cada cliente fica (R2.4, D24)" do
    assert_equal 1, measure_batata_cubinhos("hnorte", "12 × 12 mm")
    plan = ProductionPlanner.new(company: company, date: Date.new(2026, 10, 13)).call
    items = plan.items.select { |i| i.product.code == "batata_cubinhos" }
    assert_equal [ [ "10 × 10 × 10 mm", 25, %w[hbp] ], [ "12 × 12 mm", 7, %w[hnorte] ] ],
                 items.map { |i| [ i.measure, i.quantity, i.breakdown.map { |b| b.customer.code } ] }
    assert_equal [ "Batata em cubinhos", "Batata em cubinhos · 12 × 12 mm" ], items.map(&:label)
  end

  test "medida vazia e a de referência escrita de outro jeito são a mesma linha (R1.14, D24)" do
    assert_equal 1, measure_batata_cubinhos("hbp", "10x10x10")
    plan = ProductionPlanner.new(company: company, date: Date.new(2026, 10, 13)).call
    item = plan.items.find { |i| i.product.code == "batata_cubinhos" }
    assert_equal [ 1, 32, "10 × 10 × 10 mm" ], [ plan.items.count { |i| i.product.code == "batata_cubinhos" }, item.quantity, item.measure ]
  end

  test "palito sai na medida fixa mesmo com outra medida no pedido: cenoura 10 × 10 × 60 mm (R2.11, D24, D32)" do
    ActsAsTenant.with_tenant(company) do
      OrderLine.joins(:product).where(products: { code: "cenoura_palitos" }, delivery_date: Date.new(2026, 10, 14)).update_all(measure: "40 × 10 mm")
    end
    plan = ProductionPlanner.new(company: company, date: Date.new(2026, 10, 13)).call
    items = plan.items.select { |i| i.product.code == "cenoura_palitos" }
    assert_equal [ [ "10 × 10 × 60 mm", "Cenoura em palitos" ] ], items.map { |i| [ i.measure, i.label ] }
  end

  test "a mesma medida escrita de dois jeitos é uma linha, com o nome estável, sem depender da ordem do banco (D24)" do
    assert_equal 1, measure_batata_cubinhos("hbp", "12x12")
    assert_equal 1, measure_batata_cubinhos("hnorte", "12 × 12 mm")
    shown = -> { ProductionPlanner.new(company: company, date: Date.new(2026, 10, 13)).call.items.select { |i| i.product.code == "batata_cubinhos" }.map { |i| [ i.measure, i.quantity ] } }
    assert_equal [ [ "12 × 12 mm", 32 ] ], shown.call
    ActsAsTenant.with_tenant(company) do
      OrderLine.joins(:product, order: :customer).where(products: { code: "batata_cubinhos" }, customers: { code: "hbp" }, delivery_date: Date.new(2026, 10, 14))
               .update_all("quantity = order_lines.quantity + 1")
    end
    assert_equal [ [ "12 × 12 mm", 33 ] ], shown.call
  end

  # Pedidos da quinta 22/10 (produzidos na quarta 21/10), semana sem outros pedidos no seed, para os casos de mistura (D25).
  MIX_DAY = Date.new(2026, 10, 22)

  def mix_order(lines)
    ActsAsTenant.with_tenant(company) do
      assert_empty OrderLine.where(delivery_date: (MIX_DAY - 1)..(MIX_DAY + 7)) # a janela da produção de 21/10
      lines.each do |customer_code, product_code, quantity, unit, delivery_date, measure|
        order = Order.find_or_create_by!(customer: Customer.find_by!(code: customer_code), week_start: Date.new(2026, 10, 19))
        OrderLine.create!(order: order, product: Product.find_by!(code: product_code), delivery_date: delivery_date || MIX_DAY, quantity: quantity,
                          unit: unit || "kg", measure: measure)
      end
    end
    ProductionPlanner.new(company: company, date: MIX_DAY - 1).call
  end

  test "mistura entra pelos ingredientes, somada com o avulso de mesmo corte e medida (R2.8, D25)" do
    plan = mix_order([ [ "hbp", "seleta", 20 ], [ "hnorte", "cenoura_cubinhos", 10 ] ])
    assert_nil plan.item_for("seleta"), "a mistura não aparece como produto pronto"
    cenoura = plan.item_for("cenoura_cubinhos")
    assert_equal [ 17, "10 × 10 × 10 mm" ], [ cenoura.quantity, cenoura.measure ]
    assert_equal [ [ "hbp", 7, "Seleta jardineira" ], [ "hnorte", 10, nil ] ], cenoura.breakdown.map { |b| [ b.customer.code, b.quantity, b.via ] }
    assert_equal [ 10, 3 ], [ plan.item_for("batata_cubinhos").quantity, plan.item_for("vagem_cubinhos").quantity ]
    assert_equal [ "Seleta jardineira" ], plan.item_for("vagem_cubinhos").breakdown.map(&:via)
  end

  test "Vinagrete: três partes iguais que somam o pedido (R1.20, D25)" do
    plan = mix_order([ [ "hbp", "vinagrete", 20 ] ])
    parts = %w[tomate_cubinhos pimentao_verde_cubinhos cebola_cubinhos].map { |code| plan.item_for(code).quantity }
    assert_equal 20, parts.sum
    assert(parts.all? { |q| (q - BigDecimal("6.667")).abs <= BigDecimal("0.001") })
  end

  test "mistura pedida em outra unidade continua como produto pronto (percentual é sobre o peso)" do
    plan = mix_order([ [ "hbp", "seleta", 4, "un" ] ])
    assert_equal [ 4, "un" ], [ plan.item_for("seleta").quantity, plan.item_for("seleta").unit ]
    assert_nil plan.item_for("cenoura_cubinhos")
  end

  test "mistura sem composição cadastrada continua como produto pronto" do
    ActsAsTenant.with_tenant(company) { ProductComponent.where(product: Product.find_by!(code: "seleta")).delete_all }
    plan = mix_order([ [ "hbp", "seleta", 20 ] ])
    assert_equal 20, plan.item_for("seleta").quantity
  end

  test "a versão enviada guarda de qual mistura veio cada parte (D25)" do
    plan = mix_order([ [ "hbp", "seleta", 20 ], [ "hnorte", "cenoura_cubinhos", 10 ] ])
    sent = PlanPublisher.production(company: company, result: plan)
    ActsAsTenant.with_tenant(company) do
      cenoura = ProductionPlan.find(sent.id).to_result.item_for("cenoura_cubinhos")
      assert_equal [ "Seleta jardineira", nil ], cenoura.breakdown.map(&:via)
      assert_empty PlanDiff.production(ProductionPlan.find(sent.id), ProductionPlanner.new(company: company, date: MIX_DAY - 1).call)
    end
  end

  test "composição que não soma 100% deixa a mistura pronta, inteira, e a conferência avisa (D25)" do
    ActsAsTenant.with_tenant(company) { ProductComponent.where(component: Product.find_by!(code: "batata_cubinhos")).delete_all }
    plan = mix_order([ [ "hbp", "seleta", 20 ] ])
    assert_equal 20, plan.item_for("seleta").quantity
    assert_nil plan.item_for("cenoura_cubinhos")
    alert = ConferenceChecker.new(company: company, week: Date.new(2026, 10, 19)).call.find { |a| a.kind == "Mistura" }
    assert_match "Seleta jardineira: a composição soma 50%, e não 100%", alert.message
    assert_equal "Revisar a composição", alert.action.label
  end

  # A Yaksoba é de preparo no dia (R3.7): entregue em 21/10, é feita em 21/10, o mesmo dia de execução da cenoura ralada
  # avulsa entregue em 22/10 (véspera).
  test "cenoura ralada avulsa sem medida é de 3 mm e soma com a da mistura, numa linha só (R2.12, D30)" do
    plan = mix_order([ [ "hbp", "yakissoba", 2, "kg", MIX_DAY - 1 ], [ "hnorte", "cenoura_ralada", 3, "kg", MIX_DAY ] ])
    items = plan.items.select { |i| i.product.code == "cenoura_ralada" }
    assert_equal [ [ "3 mm", 3.5, "Cenoura ralada · 3 mm" ] ], items.map { |i| [ i.measure, i.quantity, i.label ] }
    assert_equal [ [ "hbp", 0.5, "Yaksoba" ], [ "hnorte", 3, nil ] ], items.first.breakdown.map { |b| [ b.customer.code, b.quantity, b.via ] }
  end

  test "o avulso com \"3mm\" escrito no pedido também soma com a mistura (R2.12, D30)" do
    plan = mix_order([ [ "hbp", "yakissoba", 2, "kg", MIX_DAY - 1 ], [ "hnorte", "cenoura_ralada", 3, "kg", MIX_DAY, "3mm" ] ])
    assert_equal [ 3.5 ], plan.items.select { |i| i.product.code == "cenoura_ralada" }.map(&:quantity)
  end

  # Preparo no dia da entrega (R3.7): temperos, folhagens e o Yaksoba vêm com "Executar em" no dia da entrega. Os
  # ingredientes do Yaksoba vão junto; a mesma cenoura ralada pedida sozinha segue na véspera.
  test "Yaksoba de preparo no dia: ingredientes no dia da entrega; a cenoura ralada avulsa fica na véspera (R3.7)" do
    mix_order([ [ "hbp", "yakissoba", 2 ], [ "hnorte", "cenoura_ralada", 3 ] ])
    eve = ProductionPlanner.new(company: company, date: MIX_DAY - 1).call
    same_day = ProductionPlanner.new(company: company, date: MIX_DAY).call
    assert_equal [ [ "hnorte", 3, nil ] ], eve.item_for("cenoura_ralada").breakdown.map { |b| [ b.customer.code, b.quantity, b.via ] }
    assert_equal [ [ "hbp", 0.5, "Yaksoba" ] ], same_day.item_for("cenoura_ralada").breakdown.map { |b| [ b.customer.code, b.quantity, b.via ] }
    assert_equal [ "Yaksoba" ], same_day.item_for("brocolis").breakdown.map(&:via)
  end

  test "folhagem de preparo no dia vem no dia da entrega; o Gerente ainda pode adiantar; in natura segue na véspera (R3.7)" do
    ActsAsTenant.with_tenant(company) do
      order = Order.create!(customer: Customer.find_by!(code: "hbp"), week_start: Date.new(2026, 10, 19))
      alface = order.lines.create!(product: Product.find_by!(code: "alface_picada"), delivery_date: MIX_DAY, quantity: 5, unit: "kg")
      assert_equal MIX_DAY, alface.execution_on
      alface.update!(execution_date: MIX_DAY - 1)
      assert_equal MIX_DAY - 1, alface.execution_on

      raw = Product.find_by!(product_group: "raw")
      raw.update!(same_day_preparation: true)
      line = order.lines.create!(product: raw, delivery_date: MIX_DAY, quantity: 5, unit: "kg")
      assert_equal MIX_DAY - 1, line.execution_on
    end
  end

  test "beterraba ralada avulsa sem medida fica na referência do corte, separada da de 3 mm da mistura (R2.4, D30)" do
    plan = mix_order([ [ "hbp", "salada_roxa", 4 ], [ "hnorte", "beterraba_ralada", 3, "kg", MIX_DAY ] ])
    items = plan.items.select { |i| i.product.code == "beterraba_ralada" }
    assert_equal [ [ "3 a 5 mm", 3 ], [ "3 mm", 1 ] ], items.map { |i| [ i.measure, i.quantity ] }.sort_by(&:first)
  end
end
