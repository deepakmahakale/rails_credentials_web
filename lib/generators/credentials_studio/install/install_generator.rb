require "rails/generators"

module CredentialsStudio
  module Generators
    class InstallGenerator < Rails::Generators::Base
      desc "Mounts Credentials Studio at /credentials (development only)."

      def mount_engine
        route <<~RUBY.chomp
          mount CredentialsStudio::Engine, at: "/credentials" if Rails.env.development?
        RUBY
      end

      def show_next_steps
        say "\nCredentials Studio is mounted. Start your server and open http://localhost:3000/credentials", :green
        say "Metadata (types, notes, timestamps, never values) will be written to config/credentials_studio.yml. Commit it."
      end
    end
  end
end
