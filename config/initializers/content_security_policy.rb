# Política de segurança de conteúdo, aplicada: o navegador bloqueia o que a política não prevê.
# Conferida no console de produção, sem violações, antes de tirar o modo de aviso.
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
end
