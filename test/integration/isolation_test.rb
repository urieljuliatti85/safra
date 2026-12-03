require "test_helper"

# Isolamento: sem sessão nenhuma rota de trabalho abre, e uma empresa não alcança os registros da outra.
class IsolationTest < ActionDispatch::IntegrationTest
  # Rotas públicas de propósito: login, health check, PWA e navegação nativa do Turbo. As de API têm o próprio token e o /api-docs só abre para admin logado.
  PUBLIC = %r{\A/(session(/new)?|up|ready|manifest|service-worker|api(/.*|-docs.*)|rails/.*|(recede|resume|refresh)_historical_location)\z}

  def sweep_routes
    Rails.application.routes.routes.filter_map do |route|
      path = route.path.spec.to_s.sub("(.:format)", "").gsub(/:\w+/, "1")
      verb = route.verb.to_s
      next if verb.blank? || path.match?(PUBLIC)
      [ verb.downcase.to_sym, path ]
    end.uniq
  end

  test "sem sessão, toda rota de trabalho manda para o login" do
    routes = sweep_routes
    assert_operator routes.size, :>, 40
    routes.each do |verb, path|
      send(verb, path)
      assert_redirected_to new_session_path, "#{verb.upcase} #{path} não exigiu login (#{response.status})"
    end
  end

  test "usuário de outra empresa recebe 404 nos cadastros e versões desta empresa" do
    other = Company.create!(name: "Outra Processadora")
    stranger = User.create!(company: other, name: "Admin B", email_address: "admin-b@isolamento.local", role: "admin", password: "senha-boa-123")
    paths = ActsAsTenant.with_tenant(company) do
      customer = Customer.first
      [ edit_customer_path(customer), edit_product_path(Product.first), edit_raw_material_path(RawMaterial.first),
        edit_cut_path(Cut.first), edit_supplier_path(Supplier.first) ]
    end
    sign_in_as(stranger)
    paths.each do |path|
      get path
      assert_response :not_found, "GET #{path} abriu registro de outra empresa"
    end
  end

  test "usuário de outra empresa não altera cadastro desta empresa" do
    other = Company.create!(name: "Outra Processadora")
    stranger = User.create!(company: other, name: "Admin B", email_address: "admin-b@isolamento.local", role: "admin", password: "senha-boa-123")
    customer = ActsAsTenant.with_tenant(company) { Customer.first }
    sign_in_as(stranger)
    patch customer_path(customer), params: { customer: { name: "Invadido" } }
    assert_response :not_found
    assert_not_equal "Invadido", ActsAsTenant.with_tenant(company) { customer.reload.name }
  end
end
