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

      # The activity log only ever gets lines appended, so git can merge two
      # branches' additions by keeping both instead of reporting a conflict.
      def union_merge_activity_log
        line = "#{RailsCredentialsWeb.config.activity_path} merge=union"
        create_file ".gitattributes", "" unless File.exist?(File.join(destination_root, ".gitattributes"))
        return if File.read(File.join(destination_root, ".gitattributes")).lines.map(&:strip).include?(line)

        append_to_file ".gitattributes", "#{line}\n"
      end

      def show_next_steps
        say "\nRails Credentials Web is mounted. Start your server and open http://localhost:3000/credentials", :green
        say "Commit #{RailsCredentialsWeb.config.metadata_path} (types, notes, who changed what and when) and " \
            "#{RailsCredentialsWeb.config.activity_path} (the activity log). Neither ever holds values."
      end
    end
  end
end
