module ApplicationHelper
  def qty(value) = Formatting.qty(value)
  def short_date(date) = Formatting.short_date(date)
  def weekday_date(date) = Formatting.weekday_date(date)
  # 3919.4 -> "3.919,4"; 198.0 -> "198"
  def kg_text(value) = number_with_precision(value, precision: 1, strip_insignificant_zeros: true, delimiter: ".", separator: ",")

  def need_text(need) = Formatting.need_text(need)

  # Por que a compra desta matéria-prima não saiu em caixas (ou tem conta incompleta).
  def purchase_note(need)
    return "sem fator ou unidade diferente de kg" if need.missing_factor
    return if need.packages
    return "processado e in natura juntos: caixas a confirmar" if need.raw_material.package_content(need.unit) && PurchasePlanner.mixed?(need)

    "sem kg por embalagem" if need.unit == "kg" && need.raw_material.missing_package_weight?
  end

  def plural(count, singular, plural_form)
    "#{count} #{count == 1 ? singular : plural_form}"
  end

  # Antecedência da produção em relação à entrega, em linguagem de cozinha.
  def lead_options
    (0..5).map { |days| [ days.zero? ? "No dia da entrega" : (days == 1 ? "1 dia antes" : "#{days} dias antes"), days ] }
  end

  # Telas do menu principal que a pessoa pode abrir. As que têm ícone viram aba na barra de baixo do celular.
  def nav_items
    [
      { label: "Pedidos", path: orders_path, controllers: %w[orders], icon: :orders, allowed: policy(:order).index? },
      { label: "Programação", path: schedule_path, controllers: %w[schedules], allowed: policy(:schedule).show? },
      { label: "Produção", path: production_path, controllers: %w[productions], icon: :production, allowed: policy(:production).show? },
      { label: "Compras", path: purchases_path, controllers: %w[purchases], icon: :purchases, allowed: policy(:purchase).show? },
      { label: "Pesagem", path: weighing_path, controllers: %w[weighings], allowed: policy(:weighing).show? },
      { label: "Estoque", path: stock_path, controllers: %w[stocks], allowed: policy(:stock).show? },
      { label: "Cadastros", path: raw_materials_path, controllers: %w[raw_materials products customers suppliers customer_aliases cuts purchase_calendars],
        allowed: policy(:raw_material).index? }
    ].select { |item| item[:allowed] }
  end

  def nav_current?(item) = item[:controllers].include?(controller_name)

  def nav_link(item)
    link_to item[:label], item[:path], class: "nav-link", "aria-current": ("page" if nav_current?(item))
  end

  def tab_link(item)
    link_to item[:path], class: "tab", "aria-current": ("page" if nav_current?(item)) do
      safe_join([ icon(item[:icon]), tag.span(item[:label]) ])
    end
  end

  # Navegação de um dia para o anterior/seguinte, mantendo a página.
  # params: o que a navegação mantém de um dia para o outro (ex.: o setor escolhido na produção).
  def day_nav(date, path_helper, **params)
    tag.div(class: "flex flex-wrap items-center gap-2") do
      safe_join([
        link_to(icon(:chevron_left), send(path_helper, date: date - 1, **params), class: "icon-btn", "aria-label": "Dia anterior"),
        tag.strong("#{weekday_date(date)}/#{date.year}", class: "num min-w-32 text-center"),
        # Escolher o dia direto, sem clicar nas setas: o GET refaz a página (os outros params, como o setor, vão ocultos).
        form_with(url: send(path_helper), method: :get, class: "inline min-w-0", data: { controller: "autosubmit" }) do
          safe_join(params.map { |k, v| hidden_field_tag(k, v, id: nil) } + [
            date_field_tag(:date, date.iso8601, class: "field w-auto max-w-36", id: nil, "aria-label": "Escolher o dia", data: { action: "change->autosubmit#submit" })
          ])
        end,
        link_to(icon(:chevron_right), send(path_helper, date: date + 1, **params), class: "icon-btn", "aria-label": "Próximo dia")
      ])
    end
  end

  def change_text(change)
    case change.kind
    when :added then "novo: #{qty(change.after)} #{change.unit}"
    when :removed then "removido (era #{qty(change.before)} #{change.unit})"
    else "#{qty(change.before)} → #{qty(change.after)} #{change.unit}"
    end
  end

  AUDIT_VERBS = {
    "create" => "criou", "update" => "alterou", "destroy" => "excluiu", "login" => "entrou no sistema",
    "logout" => "saiu do sistema", "login_failed" => "tentou entrar sem sucesso", "password_changed" => "trocou a própria senha"
  }.freeze

  # Uma mudança só: "alterou matéria-prima: Cenoura". Várias: "alterou 12 linhas de pedido".
  def audit_headline(event)
    return audit_log_headline(event.logs.first) if event.logs.one?

    event.logs.group_by { |l| [ l.action, l.auditable_type ] }.map do |(action, type), group|
      "#{AUDIT_VERBS.fetch(action)} #{group.size} #{type.constantize.model_name.human(count: group.size)}"
    end.to_sentence
  end

  def audit_log_headline(log)
    return AUDIT_VERBS.fetch(log.action) if %w[login logout login_failed password_changed].include?(log.action)

    "#{AUDIT_VERBS.fetch(log.action)} #{log.auditable_type.constantize.model_name.human}: #{log.auditable_label}"
  end

  # "Fator: 1,35 → 1,4" / "Nome: Cenoura" (criação ou exclusão mostra só um lado).
  def audit_change_text(attribute, before, after)
    if before.nil? && after.nil? then attribute
    elsif before.nil? then "#{attribute}: #{after}"
    elsif after.nil? then "#{attribute}: era #{before}"
    else "#{attribute}: #{before} → #{after}"
    end
  end

  # "Produção de 13/10 v1" ou "Compra de 12/10 v2": a versão enviada, para os avisos do desfazer.
  def sent_plan_label(plan)
    "#{plan.is_a?(ProductionPlan) ? 'Produção' : 'Compra'} de #{Formatting.short_date(plan.date)} v#{plan.version}"
  end
end
