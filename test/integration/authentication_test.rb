require "test_helper"

class AuthenticationTest < ActionDispatch::IntegrationTest
  def log_in(role, password: DEMO_PASSWORD)
    post session_path, params: { email_address: DEMO_EMAILS.fetch(role), password: password }
  end

  test "anônimo vai para o login e volta para a tela pedida depois de entrar" do
    get production_path(date: "2026-10-13")
    assert_redirected_to new_session_path
    log_in(:office)
    assert_redirected_to production_url(date: "2026-10-13")
  end

  test "a política de segurança de conteúdo vem em modo de aviso, com nonce nos scripts" do
    get new_session_path
    policy = response.headers["Content-Security-Policy-Report-Only"]
    assert_match(/script-src 'self' 'nonce-[^']+'/, policy)
    assert_match "object-src 'none'", policy
    assert_match "frame-ancestors 'none'", policy
    assert_nil response.headers["Content-Security-Policy"]
    assert_select "script[type=importmap][nonce]"
  end

  test "toda resposta pede para os buscadores não indexarem" do
    get new_session_path
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
  end

  test "tela de login em português" do
    get new_session_path
    assert_response :success
    assert_select "h1", "Entrar no Safra"
    assert_select "label", "E-mail"
    assert_select "nav[aria-label='Principal']", false
  end

  test "cada papel cai na sua tela inicial" do
    log_in(:office)
    follow_redirect!
    assert_redirected_to orders_path
    delete session_path
    log_in(:production)
    follow_redirect!
    assert_redirected_to production_path
  end

  test "senha errada não entra e mostra a mensagem" do
    log_in(:office, password: "errada-errada")
    assert_redirected_to new_session_path(email_address: DEMO_EMAILS[:office])
    follow_redirect!
    assert_match "E-mail ou senha incorretos", response.body
    get orders_path
    assert_redirected_to new_session_path
  end

  test "e-mail em maiúsculas e com espaços entra do mesmo jeito" do
    post session_path, params: { email_address: "  ESCRITORIO@safra.local ", password: DEMO_PASSWORD }
    assert_redirected_to root_url
  end

  test "usuário desativado não entra" do
    user = User.create!(company: company, name: "Ex", email_address: "ex@teste.local", role: "office", password: "senha-boa-123", active: false)
    post session_path, params: { email_address: user.email_address, password: "senha-boa-123" }
    assert_redirected_to new_session_path(email_address: user.email_address)
  end

  test "sair encerra a sessão" do
    log_in(:office)
    delete session_path
    assert_redirected_to new_session_path
    get orders_path
    assert_redirected_to new_session_path
  end

  test "senha provisória obriga a trocar antes de usar o sistema" do
    user = User.create!(company: company, name: "Nova", email_address: "nova@teste.local", role: "office", password: "provisoria-1", must_change_password: true)
    post session_path, params: { email_address: user.email_address, password: "provisoria-1" }
    get orders_path
    assert_redirected_to edit_account_password_path
    follow_redirect!
    assert_match "Sua senha é provisória", response.body
    assert_select "input[name=current_password]", false

    patch account_password_path, params: { password: "curta", password_confirmation: "curta" }
    assert_response :unprocessable_entity
    assert_match "pelo menos 8 caracteres", response.body
    patch account_password_path, params: { password: "senha-nova-123", password_confirmation: "outra-coisa-1" }
    assert_match "confirmação não é igual", response.body

    patch account_password_path, params: { password: "senha-nova-123", password_confirmation: "senha-nova-123" }
    assert_redirected_to orders_path
    assert_not user.reload.must_change_password
    get orders_path
    assert_response :success
  end

  test "trocar a senha pede a atual e derruba os outros aparelhos" do
    log_in(:office)
    other_session = user_for(:office).sessions.create!
    patch account_password_path, params: { current_password: "errada", password: "senha-nova-123", password_confirmation: "senha-nova-123" }
    assert_response :unprocessable_entity
    assert_match "senha atual não confere", response.body

    patch account_password_path, params: { current_password: DEMO_PASSWORD, password: "senha-nova-123", password_confirmation: "senha-nova-123" }
    assert_redirected_to orders_path
    assert_not Session.exists?(other_session.id)
    user_for(:office).update!(password: DEMO_PASSWORD) # devolve a senha para os outros testes
  end

  test "sessão parada há mais de 30 dias vence" do
    log_in(:office)
    Session.last.update_columns(updated_at: 31.days.ago)
    get orders_path
    assert_redirected_to new_session_path
  end

  test "sessão com mais de 90 dias vence mesmo em uso" do
    log_in(:office)
    Session.last.update_columns(created_at: 91.days.ago)
    get orders_path
    assert_redirected_to new_session_path
  end

  test "sessão em uso renova o último uso no máximo uma vez por hora" do
    log_in(:office)
    session = Session.last
    session.update_columns(updated_at: 10.days.ago)
    get orders_path
    assert_operator session.reload.updated_at, :>, 1.minute.ago
    recent = 5.minutes.ago.change(usec: 0)
    session.update_columns(updated_at: recent)
    get orders_path
    assert_equal recent, session.reload.updated_at
  end

  test "entrar apaga a sessão anterior do navegador e as vencidas" do
    log_in(:office)
    first = Session.last
    stale = user_for(:production).sessions.create!
    stale.update_columns(updated_at: 40.days.ago)
    log_in(:production)
    assert_not Session.exists?(first.id)
    assert_not Session.exists?(stale.id)
  end

  test "entrar troca o id da sessão do Rails mas mantém o destino pedido" do
    get production_path(date: "2026-10-13")
    before = request.session.id
    log_in(:office)
    assert_redirected_to production_url(date: "2026-10-13")
    assert_not_equal before, request.session.id
  end

  test "Session.find_valid recusa usuário desativado e sessão vencida" do
    user = User.create!(company: company, name: "Ex", email_address: "ex2@teste.local", role: "office", password: "senha-boa-123")
    session = user.sessions.create!
    assert_equal session, Session.find_valid(session.id)
    session.update_columns(updated_at: 31.days.ago)
    assert_nil Session.find_valid(session.id)
    session.update_columns(updated_at: Time.current)
    user.update_columns(active: false)
    assert_nil Session.find_valid(session.id)
    assert_nil Session.find_valid(nil)
  end

  test "10 erros no mesmo e-mail bloqueiam o login, até com a senha certa" do
    with_memory_cache do
      10.times { log_in(:office, password: "errada-errada") }
      log_in(:office)
      assert_redirected_to new_session_path(email_address: DEMO_EMAILS[:office])
      follow_redirect!
      assert_match "Muitas tentativas", response.body
      get orders_path
      assert_redirected_to new_session_path
    end
  end

  test "login certo zera a contagem de erros" do
    with_memory_cache do
      9.times { log_in(:office, password: "errada-errada") }
      log_in(:office)
      assert_redirected_to root_url
      delete session_path
      9.times { log_in(:office, password: "errada-errada") }
      log_in(:office)
      assert_redirected_to root_url
    end
  end

  test "e-mail que não existe também é bloqueado, igual ao que existe" do
    with_memory_cache do
      10.times { post session_path, params: { email_address: "ninguem@teste.local", password: "errada-errada" } }
      post session_path, params: { email_address: "ninguem@teste.local", password: "errada-errada" }
      follow_redirect!
      assert_match "Muitas tentativas", response.body
    end
  end

  test "senha óbvia é recusada ao trocar a senha" do
    log_in(:office)
    [ "12345678", "SENHA123", DEMO_EMAILS[:office] ].each do |obvious|
      patch account_password_path, params: { current_password: DEMO_PASSWORD, password: obvious, password_confirmation: obvious }
      assert_response :unprocessable_entity
      assert_match "muito comum", response.body
    end
  end

  test "senha igual ao nome da empresa é recusada" do
    user = User.new(company: company, name: "Nova", email_address: "nova2@teste.local", role: "office", password: company.name)
    assert_not user.valid?
    assert_includes user.errors[:password].join, "muito comum"
  end

  private

  def with_memory_cache
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    yield
  ensure
    Rails.cache = original
  end
end
