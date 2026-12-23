# frozen_string_literal: true

require 'sinatra/base'
require_relative '../client/s3/config_objects'
require_relative '../client/s3/workflow_objects'

# custom sinatra routes
module Sinatra
  # client specific routes
  module UC3S3WorkflowRoutes
    def self.registered(app)
      app.get '/ops/object-maint-workflow/list' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3S3::WorkflowObjectsClient.client.list_workflow_paths
        )
      end

      app.get '/ops/object-maint-workflow/list/*' do |path|
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3S3::WorkflowObjectsClient.client.list_workflows(path.to_s)
        )
      end

      app.post '/ops/object-maint-workflow/upload' do
        dir = request.params.fetch('dir', '')
        file = request.params.fetch('file', '')

        UC3S3::WorkflowObjectsClient.client.upload_workflow(dir, file, body: request.body.read)
        content_type :json
        {
          message: "Successfully uploaded workflow file #{file} to directory #{dir}",
          redirect: "/ops/object-maint-workflow/list/#{dir}",
          modal: true
        }.to_json
      rescue StandardError => e
        content_type :json
        { :error => e.message }.to_json
      end
    end
  end
  register UC3S3WorkflowRoutes
end
