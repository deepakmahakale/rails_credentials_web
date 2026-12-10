require "test_helper"
require "rails/generators/test_case"
require "generators/rails_credentials_web/install/install_generator"

class InstallGeneratorTest < Rails::Generators::TestCase
  tests RailsCredentialsWeb::Generators::InstallGenerator
  destination APP_ROOT.join("generator")

  setup do
    prepare_destination
    FileUtils.mkdir_p(File.join(destination_root, "config"))
    File.write(File.join(destination_root, "config/routes.rb"), "Rails.application.routes.draw do\nend\n")
  end

  test "mounts the engine and union-merges the activity log, once" do
    run_generator
    run_generator
    assert_file "config/routes.rb", /mount RailsCredentialsWeb::Engine, at: "\/credentials" if Rails.env.development\?/
    assert_file ".gitattributes" do |content|
      assert_equal 1, content.scan("config/credentials_activity.jsonl merge=union").size
    end
  end

  test "keeps an existing .gitattributes" do
    File.write(File.join(destination_root, ".gitattributes"), "*.png binary\n")
    run_generator
    assert_file ".gitattributes", "*.png binary\nconfig/credentials_activity.jsonl merge=union\n"
  end
end
