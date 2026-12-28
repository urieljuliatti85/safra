# Separação e pesagem dos in natura (R2.15): uma folha por cliente, produtos nas linhas, a unidade do pedido e, em cada
# dia de entrega, o par Un (pedido) e Kg (peso real). Kg sem anotação fica em branco para a expedição preencher.
class WeeklyWeighingPdf < BasePdf
  # week: segunda a domingo; stops: WeighingList só com in natura.
  def initialize(week:, stops:)
    super(page_layout: :landscape)
    @week = week
    @stops = stops
  end

  private

  def build
    pdf.text "Separação e pesagem dos in natura", size: 18, style: :bold
    pdf.text "Datas de entrega de #{Formatting.short_date(@week.first)} a #{Formatting.short_date(@week.last)}/#{@week.last.year}", size: 10, color: SOFT
    pdf.move_down 10
    return pdf.text "Nenhuma entrega de in natura nesta semana." if @stops.empty?

    # Segunda a sábado; o domingo só entra quando há entrega.
    sunday = @stops.any? { |stop| stop.lines.any? { |line| line.delivery_date.sunday? } }
    days = sunday ? @week.to_a : @week.first(6)
    @stops.each_with_index do |stop, index|
      pdf.start_new_page if index.positive?
      sheet(stop, days)
    end
  end

  def sheet(stop, days)
    header = [
      [ { content: stop.customer.name, colspan: 2 + (days.size * 2) } ],
      [ { content: "Produto", rowspan: 2 }, { content: "UN.", rowspan: 2 } ] + days.map { |day| { content: Formatting.weekday_date(day), colspan: 2 } },
      [ "Un", "Kg" ] * days.size
    ]
    rows = stop.lines.group_by { |line| [ line.product.name, line.measure.presence, line.unit ] }.map do |(name, measure, unit), lines|
      by_day = lines.group_by(&:delivery_date)
      [ [ name, measure ].compact.join(" "), unit ] + days.flat_map { |day| cells(by_day[day]) }
    end

    product_width = 150
    unit_width = 30
    day_width = (pdf.bounds.width - product_width - unit_width) / (days.size * 2)
    pdf.table(header + rows, header: 3, column_widths: [ product_width, unit_width ] + [ day_width ] * (days.size * 2),
                             cell_style: { size: 9, padding: [ 6, 3 ], border_width: 0.5, border_color: SOFT, text_color: INK }) do |t|
      t.rows(0..2).font_style = :bold
      t.row(0).size = 13
      t.rows(1..2).align = :center
      t.columns(2..-1).rows(3..-1).align = :right
    end
  end

  # [ pedido, peso real ] do dia; o peso só sai quando todas as linhas do dia foram pesadas.
  def cells(lines)
    return [ "", "" ] unless lines

    weights = lines.map(&:actual_kg)
    [ Formatting.qty(lines.sum(&:quantity)), weights.none?(&:nil?) ? Formatting.qty(weights.sum) : "" ]
  end
end
