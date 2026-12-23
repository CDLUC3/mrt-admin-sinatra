# frozen_string_literal: true

require 'sinatra/base'
require_relative '../client/s3/report_objects'

# custom sinatra routes
module Sinatra
  # client specific routes
  module UC3S3ReportRoutes
    def self.registered(app)
      app.get '/ops/s3-reports/retrieve' do
        rpt = request.params.fetch('report', '')
        redirect '/ops/s3-reports' if rpt.empty?

        rpt = URI.decode_www_form_component(rpt)

        redirect UC3S3::ReportObjectsClient.client.get_report(rpt)
      end

      app.get '/ops/s3-reports/inline' do
        rpt = request.params.fetch('report', '')
        content_type = request.params.fetch('content_type', 'text/plain')
        redirect '/ops/s3-reports' if rpt.empty?

        rpt = URI.decode_www_form_component(rpt)

        response.headers.delete('Content-Disposition')
        content_type content_type
        UC3S3::ReportObjectsClient.client.retrieve_report(rpt)
      end

      app.get '/ops/s3-reports/inline-yaml' do
        rpt = request.params.fetch('report', '')
        redirect '/ops/s3-reports' if rpt.empty?

        rpt = URI.decode_www_form_component(rpt)

        response.headers.delete('Content-Disposition')
        json = UC3S3::ReportObjectsClient.client.retrieve_report(rpt)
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
          UC3S3::ReportObjectsClient.client.get_unit_test_results(rpt)
        )
      end

      app.get '/ops/s3-reports/*' do |folder|
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3S3::ReportObjectsClient.client.list_reports("#{folder}/")
        )
      end

      app.get '/saved-reports/list' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3S3::ReportObjectsClient.client.list_reports('reports/', show_url: true)
        )
      end

      app.get '/saved-reports/retrieve' do
        rpt = request.params.fetch('report', '')
        redirect '/saved-reports/list' if rpt.empty?

        rpt = URI.decode_www_form_component(rpt)

        redirect UC3S3::ReportObjectsClient.client.get_report(rpt)
      end

      app.get '/saved-reports/url' do
        rpt = request.params.fetch('report', '')
        redirect '/saved-reports/list' if rpt.empty?

        rpt = URI.decode_www_form_component(rpt)

        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3S3::ReportObjectsClient.client.get_report_url(rpt)
        )
      end
    end
  end
  register UC3S3ReportRoutes
end
