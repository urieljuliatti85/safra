# Quem pode abrir a documentação da API (/api-docs): administrador logado no navegador, de empresa ativa e já com a
# senha definitiva. É quem cria as chaves da API. Para os outros a rota não existe (404), nem o login aparece.
class ApiDocsAccess
  def self.matches?(request)
    session = Session.find_valid(request.cookie_jar.signed[:session_id])
    session.present? && session.user.admin? && !session.user.must_change_password
  end
end
