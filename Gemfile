source 'https://rubygems.org'

gem 'rails', '~> 8.1', '>= 8.1.4.1'

gem 'puma', '~> 7.2'
# gem "sprockets-rails"

group :development, :test do
  gem 'spring'
  gem 'minitest-reporters'
  gem 'pry', '~> 0.14.2'
  # pry loads ostruct, a default gem that leaves the default set in Ruby 4.0;
  # declaring it here silences the deprecation warning and future-proofs.
  gem 'ostruct'
end

gem 'redis'

# Held at 2.x since Rails 7.2, whose :redis_cache_store failed on boot with
# connection_pool 3.x (ConnectionPool.new signature change -> ArgumentError).
# Rails 8.1's store accepts 3.x; lift the pin in a change of its own, after a
# production boot on 3.x.
gem 'connection_pool', '< 3'

gem 'rbnacl'

gem 'base32'

# Relay-side error telemetry; the SDK stays disabled unless SENTRY_DSN is set
gem 'sentry-ruby'
gem 'sentry-rails'

# To use bundle install
# gem install bundler

# To use ActiveModel has_secure_password
# gem 'bcrypt', '~> 3.1.7'

# To use Jbuilder templates for JSON
# gem 'jbuilder'

# Deploy with Capistrano
# gem 'capistrano', :group => :development

# To use debugger
# gem 'ruby-debug19', :require => 'ruby-debug'
