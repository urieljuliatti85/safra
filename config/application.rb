require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Safra
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    config.time_zone = "America/Sao_Paulo"

    # "Como funciona" e tour guiado escondidos por enquanto (09/11/2026): a implementação fica. Para mostrar de novo,
    # SAFRA_GUIDES=1 no ambiente ou true aqui.
    config.x.guides_enabled = ENV["SAFRA_GUIDES"] == "1"
    # Sistema interno: além do robots.txt, o noindex tira da busca a URL que algum link já tenha divulgado.
    config.action_dispatch.default_headers["X-Robots-Tag"] = "noindex, nofollow"
    config.i18n.default_locale = :"pt-BR"
    config.i18n.available_locales = %i[pt-BR en]
    # config.eager_load_paths << Rails.root.join("extras")
  end
end
