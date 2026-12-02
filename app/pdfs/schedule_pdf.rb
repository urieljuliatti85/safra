# Programação em quatro dias (R3.3, R3.4, D35): por cliente e data de entrega, com a marca de cada item.
class SchedulePdf < BasePdf
  def initialize(date:, end_date:, groups:)
    super()
    @date = date
    @end_date = end_date
    @groups = groups
  end

  private

  # No molde da folha impressa do Gerente de Produção: uma coluna por dia de entrega e, em cada cliente, a lista
  # "quantidade PRODUTO" do dia. Item já pronto leva "*" (a fonte do PDF não tem o ponto).
  def build
    days = (@date..@end_date).to_a
    total = @groups.sum { |g| g.entries.sum(&:quantity) }
    header "Programação de produção", "#{Formatting.weekday_date(@date)} a #{Formatting.weekday_date(@end_date)}/#{@end_date.year} · total #{Formatting.qty(total)} · * já pronto", nil
    pdf.text "Nenhuma entrega neste período." if @groups.empty?
    @groups.each do |group|
      by_day = group.entries.group_by(&:delivery_date)
      cells = days.map do |day|
        (by_day[day] || []).map { |e| "#{Formatting.qty(e.quantity)}#{" #{e.unit}" unless e.unit == 'kg'}  #{e.product.name.upcase}#{' *' if e.mark == 'ready'}" }.join("\n")
      end
      section group.customer.name, "#{group.entries.size} itens"
      table days.map { |d| Formatting.weekday_date(d).upcase }, [ cells ], widths: Array.new(days.size, pdf.bounds.width / days.size)
    end
  end
end
