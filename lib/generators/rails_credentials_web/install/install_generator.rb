require "rails/generators"

module RailsCredentialsWeb
  module Generators
    class InstallGenerator < Rails::Generators::Base
      desc "Mounts Rails Credentials Web at /credentials (development only)."

      def mount_engine
        route <<~RUBY.chomp
          mount RailsCredentialsWeb::Engine, at: "/credentials" if Rails.env.development?
        RUBY
      end

      def show_next_steps
        say "\nRails Credentials Web is mounted. Start your server and open http://localhost:3000/credentials", :green
        say "Metadata (types, notes, timestamps, never values) will be written to config/credentials_meta.yml. Commit it."
      end
    end
  end
end
