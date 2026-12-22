# frozen_string_literal: true

require 'sinatra/base'
require_relative '../client/s3/config_objects'

# custom sinatra routes
module Sinatra
  # client specific routes
  module UC3S3Routes
    def get_owners
      data = {}
      UC3Query::QueryClient.client.query('/queries/misc/owner', {}).table_data.each do |row|
        data[row[:ark]] = row[:name]
      end
      data
    end

    def get_nodes
      data = {}
      UC3Query::QueryClient.client.query('/ops/storage/db/nodes', {}).table_data.each do |row|
        data[row[:node_number]] = "#{row[:node_number]} #{row[:description]} (#{row[:object_count]})"
      end
      data
    end

    def get_slas
      data = {}
      UC3Query::QueryClient.client.query('/queries/misc/sla', {}).table_data.each do |row|
        data[row[:ark]] = row[:name]
      end
      data
    end

    def get_collections
      data = {}
      UC3Query::QueryClient.client.query('/ops/collections/list', {}).table_data.each do |row|
        data[row[:ark]] = row[:name]
      end
      data
    end

    def get_notification_map
      UC3S3::ConfigObjectsClient.client.notification_map
    end

    def self.registered(app)
      app.get '/ops/collections/management/slas' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query('/queries/misc/admin-sla', {})
        )
      end

      app.post '/ops/collections/management/create-sla' do
        UC3S3::ConfigObjectsClient.client.create_sla(request.params)
        redirect '/ops/collections/management/slas'
      end

      app.get '/ops/collections/management/create-sla' do
        erb :colladmin_sla, layout: :page_layout, locals: {
          context: AdminUI::Context.new(request.path, request.params)
        }
      end

      app.get '/ops/collections/management/owners' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query('/queries/misc/admin-owner', {})
        )
      end

      app.post '/ops/collections/management/create-owner' do
        UC3S3::ConfigObjectsClient.client.create_owner(request.params)
        redirect '/ops/collections/management/owners'
      end

      app.get '/ops/collections/management/create-owner' do
        erb :colladmin_owner, layout: :page_layout, locals: {
          context: AdminUI::Context.new(request.path, request.params),
          slas: get_slas
        }
      end

      app.get '/ops/collections/management/collections' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query('/queries/misc/admin-collection', {})
        )
      end

      app.post '/ops/collections/management/create-collection' do
        ark = UC3S3::ConfigObjectsClient.client.create_collection(request.params)
        erb :colladmin_profile, layout: :page_layout, locals: {
          context: AdminUI::Context.new(request.path, request.params),
          profile: UC3S3::ConfigObjectsClient.client.make_profile(request.params, ark: ark),
          profile_name: "#{request.params.fetch('name', '')}_content"
        }
      end

      app.get '/ops/collections/management/create-collection' do
        erb :colladmin_collection, layout: :page_layout, locals: {
          context: AdminUI::Context.new(request.path, request.params),
          owners: get_owners,
          notifications: get_notification_map,
          nodes: get_nodes
        }
      end

      app.get '/ops/collections/management/profiles' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3S3::ConfigObjectsClient.client.list_profiles
        )
      end

      app.get '/ops/collections/management/profiles/*' do |profile|
        content_type :text
        UC3S3::ConfigObjectsClient.client.get_profile(profile)
      end

      app.get '/merritt_manifest' do
        content_type :json
        UC3S3::ConfigObjectsClient.client.get_ecs_release_manifest.to_json
      end

      app.get '/ops/s3-reports/retrieve' do
        rpt = request.params.fetch('report', '')
        redirect '/ops/s3-reports' if rpt.empty?

        rpt = URI.decode_www_form_component(rpt)

        redirect UC3S3::ConfigObjectsClient.client.get_report(rpt)
      end

      app.get '/ops/s3-reports/inline' do
        rpt = request.params.fetch('report', '')
        content_type = request.params.fetch('content_type', 'text/plain')
        redirect '/ops/s3-reports' if rpt.empty?

        rpt = URI.decode_www_form_component(rpt)

        response.headers.delete('Content-Disposition')
        content_type content_type
        UC3S3::ConfigObjectsClient.client.retrieve_report(rpt)
      end

      app.get '/ops/s3-reports/inline-yaml' do
        rpt = request.params.fetch('report', '')
        redirect '/ops/s3-reports' if rpt.empty?

        rpt = URI.decode_www_form_component(rpt)

        response.headers.delete('Content-Disposition')
        json = UC3S3::ConfigObjectsClient.client.retrieve_report(rpt)
        begin
          content_type 'text/yaml'
          YAML.dump(::JSON.parse(json))
        rescue StandardError => e
          puts "Error converting JSON to YAML: #{e.message}"
          content_type :json
          json
        end
      end

      app.get '/ops/s3-reports/unit-test-results' do
        rpt = request.params.fetch('report', '')
        redirect '/ops/s3-reports' if rpt.empty?

        rpt = URI.decode_www_form_component(rpt)

        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3S3::ConfigObjectsClient.client.get_unit_test_results(rpt)
        )
      end

      app.get '/ops/s3-reports/*' do |folder|
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3S3::ConfigObjectsClient.client.list_reports("#{folder}/")
        )
      end

      app.get '/saved-reports/list' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3S3::ConfigObjectsClient.client.list_reports('reports/', show_url: true)
        )
      end

      app.get '/saved-reports/retrieve' do
        rpt = request.params.fetch('report', '')
        redirect '/saved-reports/list' if rpt.empty?

        rpt = URI.decode_www_form_component(rpt)

        redirect UC3S3::ConfigObjectsClient.client.get_report(rpt)
      end

      app.get '/saved-reports/url' do
        rpt = request.params.fetch('report', '')
        redirect '/saved-reports/list' if rpt.empty?

        rpt = URI.decode_www_form_component(rpt)

        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3S3::ConfigObjectsClient.client.get_report_url(rpt)
        )
      end

      app.get '/ops/show-deleted-files/*' do |path|
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3S3::ConfigObjectsClient.client.list_deleted_files(path: path.to_s)
        )
      end

      app.post '/ops/restore-deleted-object-version' do
        UC3S3::ConfigObjectsClient.client.restore_deleted_object_version(
          request.params.fetch('key', ''),
          request.params.fetch('version_id', '')
        ).to_json
      end

      app.get '/ops/object-maint-workflow/list' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3S3::ConfigObjectsClient.client.list_workflow_paths
        )
      end

      app.get '/ops/object-maint-workflow/list/*' do |path|
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3S3::ConfigObjectsClient.client.list_workflows(path.to_s)
        )
      end

      app.post '/ops/object-maint-workflow/upload' do
        dir = request.params.fetch('dir', '')
        file = request.params.fetch('file', '')

        UC3S3::ConfigObjectsClient.client.upload_workflow(dir, file, body: request.body.read)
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
  register UC3S3Routes
end
