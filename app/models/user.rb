# Pessoa que entra no sistema. Não usa acts_as_tenant: o login precisa achar o usuário antes de saber a empresa.
class User < ApplicationRecord
  ROLES = %w[admin office production].freeze
  ROLE_LABELS = { "admin" => "Administrador", "office" => "Escritório", "production" => "Produção" }.freeze

  has_secure_password
  include Auditable
  audited except: %w[must_change_password tour_seen_at]

  def audit_label = "#{name} (#{email_address})"
  has_many :sessions, dependent: :destroy
  has_many :push_subscriptions, dependent: :destroy
  belongs_to :company

  normalizes :email_address, with: ->(e) { e.strip.downcase }

  validates :name, presence: true
  validates :email_address, presence: true, uniqueness: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :role, inclusion: { in: ROLES }
  validates :password, length: { minimum: 8, too_short: "precisa ter pelo menos 8 caracteres" }, allow_nil: true
  validate :password_not_obvious, if: -> { password.present? }

  scope :active, -> { where(active: true) }
  scope :admins, -> { where(role: "admin") }

  ROLES.each do |role|
    define_method(:"#{role}?") { self.role == role }
  end

  # Senha provisória legível (sem 0, O, I, l, 1), mostrada uma vez ao administrador.
  def self.generate_provisional_password
    SecureRandom.alphanumeric(10).tr("0OIl1", "abcde")
  end

  # Lista local, sem consulta a serviço externo: a senha não sai do servidor. NIST 800-63B prefere recusar as conhecidas
  # a exigir símbolo e maiúscula. Só vale a partir de 8 caracteres, o que a regra de tamanho já deixa passar.
  COMMON_PASSWORDS = %w[
    12345678 123456789 1234567890 87654321 11111111 00000000 12341234 123123123 123456789a
    password password1 password123 qwertyui qwerty123 abc12345 abcd1234 iloveyou
    senha123 senha1234 senha12345 senhasenha senha@123 mudar123 admin123 admin1234 brasil123
    safra123 safra2026 safra@123 hortifruti hortifruti123
  ].freeze

  def role_label
    ROLE_LABELS.fetch(role)
  end

  # Gera uma senha provisória legível, grava e devolve para o admin repassar uma única vez.
  def reset_to_provisional_password!
    provisional = User.generate_provisional_password
    update!(password: provisional, password_confirmation: provisional, must_change_password: true)
    sessions.destroy_all
    provisional
  end

  # Desativa sem apagar (o histórico continua apontando para a pessoa) e derruba as sessões abertas.
  def deactivate!
    update!(active: false)
    sessions.destroy_all
  end

  private

  def password_not_obvious
    typed = password.downcase
    obvious = COMMON_PASSWORDS.include?(typed) ||
              [ email_address.to_s, email_address.to_s.split("@").first.to_s, company&.name.to_s ].any? { |known| known.present? && known.downcase == typed }
    errors.add(:password, "é muito comum ou igual ao e-mail ou ao nome da empresa") if obvious
  end
end
