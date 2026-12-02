require "test_helper"

# Prazo de alteração em aberto (02/12/2026): nenhuma alteração pede confirmação das 48 h.
class OrderAlterationNoticeTest < ActiveSupport::TestCase
  setup do
    ActsAsTenant.current_tenant = company
    @customer = Customer.find_by!(code: "hnorte")
    @order = Order.find_by!(customer: @customer, week_start: Date.new(2026, 10, 12))
    @product = Product.find_by!(code: "cenoura_ralada")
    @key = "#{@product.id}|kg"
    @current = @order.lines.where(product: @product, delivery_date: "2026-10-14").sum(:quantity)
  end

  teardown { ActsAsTenant.current_tenant = nil }

  def save(cells, **options) = OrderGridSaver.new(order: @order, quantities: { @key => cells }, **options).call

  test "prazo em aberto: mudar com menos de 48 h grava sem confirmação, e nada pede a caixa" do
    travel_to Time.zone.local(2026, 10, 13, 10) do
      assert save({ "2026-10-14" => "99" }).ok?
      assert_equal 99, @order.lines.where(product: @product, delivery_date: "2026-10-14").sum(:quantity)
      assert_not @order.versions.order(:version).last.late_confirmed?
      assert_empty OrderGridSaver.new(order: @order, quantities: { @key => { "2026-10-14" => "5" } }).late_alterations_preview
      assert_empty OrderGrid.new(order: @order).late_dates
    end
  end

  test "com 48 h ou mais não pede; produto novo no dia (pedido extra) fica de fora até a A.5" do
    travel_to Time.zone.local(2026, 10, 11, 23) { assert save({ "2026-10-14" => "99" }).ok? }

    travel_to Time.zone.local(2026, 10, 14, 8) do
      new_product = Product.find_by!(code: "jilo_cubos")
      assert OrderGridSaver.new(order: @order, quantities: { "#{new_product.id}|kg" => { "2026-10-14" => "5" } }).call.ok?
    end
  end

  test "restaurar uma versão não pede a confirmação" do
    travel_to(Time.zone.local(2026, 10, 10, 9)) { save({ "2026-10-14" => "99" }) }
    travel_to Time.zone.local(2026, 10, 14, 8) do
      assert OrderVersionRestorer.new(version: @order.versions.order(:version).first).call.ok?
    end
  end
end
