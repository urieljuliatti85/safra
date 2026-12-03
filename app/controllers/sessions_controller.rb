class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[new create]
  skip_before_action :require_password_change
  skip_after_action :verify_authorized
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_session_path, alert: TOO_MANY }

  LOGIN_FAILURES_LIMIT = 10
  LOGIN_FAILURES_WINDOW = 5.minutes
  TOO_MANY = "Muitas tentativas. Espere alguns minutos e tente de novo."

  before_action :refuse_locked_login, only: :create

  # Com alguém já logado neste navegador, a tela diz quem é antes de deixar entrar com outra conta:
  # o login é um só por navegador, e entrar por cima troca a pessoa em todas as abas.
  def new
  end

  def create
    user = User.active.joins(:company).where(companies: { active: true }).authenticate_by(params.permit(:email_address, :password))
    if user
      Rails.cache.delete(failures_key)
      start_new_session_for user
      AuditLog.record_event("login", user: user, request: request)
      redirect_to after_authentication_url
    else
      count_failed_login
      record_failed_login
      redirect_to new_session_path(email_address: params[:email_address]), alert: "E-mail ou senha incorretos."
    end
  end

  def destroy
    AuditLog.record_event("logout", user: Current.user, request: request) if Current.user
    terminate_session
    redirect_to new_session_path, status: :see_other
  end

  private

  # O limite por e-mail conta também o e-mail que não existe, para o bloqueio não revelar quem tem conta.
  def failures_key = "login-failures:#{Digest::SHA256.hexdigest(params[:email_address].to_s.strip.downcase)}"

  def refuse_locked_login
    return if Rails.cache.read(failures_key).to_i < LOGIN_FAILURES_LIMIT

    redirect_to new_session_path(email_address: params[:email_address]), alert: TOO_MANY
  end

  def count_failed_login
    Rails.cache.write(failures_key, Rails.cache.read(failures_key).to_i + 1, expires_in: LOGIN_FAILURES_WINDOW)
  end

  # Tentativa errada de uma pessoa cadastrada fica no histórico dela. E-mail desconhecido não tem empresa: fica de fora.
  def record_failed_login
    user = User.find_by(email_address: params[:email_address].to_s.strip.downcase)
    return unless user

    AuditLog.record_event("login_failed", user: user, request: request,
                          details: { "Motivo" => [ nil, failure_reason(user) ] })
  end

  def failure_reason(user)
    if !user.company.active? then "empresa suspensa"
    elsif !user.active? then "usuário desativado"
    else "senha incorreta"
    end
  end
end
