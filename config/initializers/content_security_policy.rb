# Política de segurança de conteúdo. Em report_only: o navegador só avisa no console o que bloquearia, sem bloquear nada.
# Para aplicar de verdade, conferir o console nas telas principais (celular e computador) e tirar a linha report_only.
# style-src leva 'unsafe-inline' porque várias telas usam style="..." (larguras e barras dos indicadores), que nonce não cobre.
Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src :self
    policy.script_src  :self
    policy.style_src   :self, :unsafe_inline
    policy.img_src     :self, :data
    policy.font_src    :self, :data
    policy.connect_src :self
    policy.worker_src  :self
    policy.manifest_src :self
    policy.object_src  :none
    policy.base_uri    :self
    policy.form_action :self
    policy.frame_ancestors :none
  end

  # Estável durante a sessão, como o Turbo espera; sem sessão ainda (tela de entrar), um valor novo por requisição.
  config.content_security_policy_nonce_generator = ->(request) { request.session.id.to_s.presence || SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[script-src]
  config.content_security_policy_report_only = true
end
