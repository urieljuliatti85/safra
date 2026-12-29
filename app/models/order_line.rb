class OrderLine < ApplicationRecord
  # Crivo (ou pente, 30 ovos) e dúzia vêm da R1.21 (D9).
  UNITS = %w[kg un cx mç crivo dz].freeze
  # Teto de digitação, bem abaixo do que cabe em decimal(10,3): um número maior é erro de digitação.
  MAX_QUANTITY = 1_000_000
  # Marca de andamento na Programação (R3.4, D35), escolhida pelo Gerente de Produção. A quantidade não se divide.
  SCHEDULE_MARKS = { "produce" => "produzir no dia", "ready" => "já pronto" }.freeze
  SCHEDULE_SYMBOLS = { "produce" => "□", "ready" => "•" }.freeze

  acts_as_tenant :company
  include Auditable
  audited except: %w[order_id]

  def audit_label = "#{product&.name} · #{order&.customer&.short_name} · entrega #{delivery_date.strftime('%d/%m/%Y')}"

  belongs_to :order
  belongs_to :product

  validates :delivery_date, presence: true
  validates :quantity, numericality: { greater_than_or_equal_to: 0, less_than: MAX_QUANTITY }
  validates :unit, inclusion: { in: UNITS }
  validates :schedule_mark, inclusion: { in: SCHEDULE_MARKS.keys }
  validates :actual_kg, numericality: { greater_than_or_equal_to: 0, less_than: MAX_QUANTITY }, allow_nil: true
  validate :execution_date_before_delivery

  # Dia de execução (esteira simplificada, passo 4): o que o Gerente de Produção escolheu ou, sem escolha, o dia padrão.
  # A Planilha de Produção e a compra seguem esse dia.
  def execution_on = execution_date || default_execution_on

  # Sem escolha: a véspera da entrega (3.2) ou, no produto de preparo no dia (R3.7: temperos, folhagens, Yaksoba), o
  # próprio dia da entrega. Os ingredientes de uma mistura seguem o dia do item da mistura.
  def default_execution_on = product&.prepared_on_delivery_day? ? delivery_date : delivery_date - 1

  # Calendário aberto (anotação de 02/12/2026): a semana do pedido, de segunda a domingo (ex.: 12/10 a 18/10). Os 2 dias
  # antes da entrega entram também quando caem na semana anterior (R3.12).
  def execution_options
    week = (delivery_date.beginning_of_week..delivery_date.end_of_week).to_a
    (week | [ delivery_date - 2, delivery_date - 1, default_execution_on ]).sort
  end

  delegate :customer, to: :order

  # Peso real da pesagem (R2.6, R2.7), em kg. Aceita vírgula decimal ("12,5"); vazio é ainda não pesado.
  def actual_kg=(value)
    super(value.is_a?(String) ? value.strip.tr(",", ".").presence : value)
  end

  private

  def execution_date_before_delivery
    return if execution_date.nil? || delivery_date.nil? || execution_options.include?(execution_date)

    errors.add(:execution_date, "deve ser um dia da semana do pedido ou até 2 dias antes da entrega")
  end
end
