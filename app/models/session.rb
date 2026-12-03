# Sessão de um navegador. Vale 30 dias sem uso e no máximo 90 dias desde o login; quem decide é o servidor,
# então apagar a linha (logout, senha nova, usuário desativado) encerra a sessão na hora.
class Session < ApplicationRecord
  IDLE_LIMIT = 30.days
  ABSOLUTE_LIMIT = 90.days
  TOUCH_EVERY = 1.hour # renovar a cada requisição seria uma escrita por clique

  belongs_to :user

  scope :live, -> { where(created_at: ABSOLUTE_LIMIT.ago..).where(updated_at: IDLE_LIMIT.ago..) }
  scope :expired, -> { where(created_at: ...ABSOLUTE_LIMIT.ago).or(where(updated_at: ...IDLE_LIMIT.ago)) }
  # Só vale a sessão de quem ainda está ativo e de uma empresa que não foi suspensa.
  scope :of_active_user, -> { joins(user: :company).where(users: { active: true }, companies: { active: true }) }

  # Única porta de entrada da sessão: HTTP, Action Cable e /api-docs passam por aqui.
  def self.find_valid(id)
    return if id.blank?

    live.of_active_user.find_by(id: id)&.tap { |session| session.touch if session.updated_at < TOUCH_EVERY.ago }
  end
end
