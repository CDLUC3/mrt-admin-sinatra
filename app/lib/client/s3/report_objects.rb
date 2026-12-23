# frozen_string_literal: true

require 'aws-sdk-s3'
require 'json-schema'
require_relative '../uc3_client'
require_relative 's3_objects'

# Scope custom code for UC3 to distinguish from 3rd party classes
module UC3S3
  # Query for repository images by tag
  class ReportObjectsClient < UC3::S3ObjectsClient
    MAX_DELETE_DETAILS = 25

    def self.client
      UC3::UC3Client.clients.fetch(self.class.to_s, ReportObjectsClient.new)
    end

    def initialize
      super
      @config_objects = {}

      @report_bucket = ENV.fetch('S3REPORT_BUCKET', 'mrt-reports')

      super(enabled: !@s3_client.nil?)
    rescue StandardError => e
      # logger.error(e)
      super(enabled: false, message: e.to_s)
    end

    def enabled
      !@s3_client.nil?
    end

    def create_report(path, body, content_type: nil)
      arg = {
        body: body,
        bucket: @report_bucket,
        key: path
      }
      arg[:content_type] = content_type unless content_type.nil?
      @s3_client.put_object(arg)
    end

    def get_report(path)
      url, = @s3_presigner.presigned_request(
        :get_object,
        bucket: @report_bucket,
        key: path,
        expires_in: 604_800 # 7 days which is max allowed by AWS
      )
      url
    end

    def retrieve_report(path)
      @s3_client.get_object(
        bucket: @report_bucket,
        key: path
      ).body.read
    end

    def get_unit_test_results(path)
      table = AdminUI::FilterTable.new(
        columns: [
          AdminUI::Column.new(:Route, header: 'Route'),
          AdminUI::Column.new(:Result, header: 'Result'),
          AdminUI::Column.new(:Rows, header: 'Rows', cssclass: 'int'),
          AdminUI::Column.new(:Status, header: 'Status Code', cssclass: 'int'),
          AdminUI::Column.new(:Size, header: 'Size', cssclass: 'int'),
          AdminUI::Column.new(:Time, header: 'Time', cssclass: 'float'),
          AdminUI::Column.new(:Title, header: 'Title'),
          AdminUI::Column.new(:status, header: 'Status')
        ]
      )
      row = {}
      retrieve_report(path).each_line do |line|
        next unless line.start_with?('Result:')

        row = { status: 'PASS' }
        line.strip.split(';').each do |kv|
          k, v = kv.split(': ')
          k = k.strip.to_sym
          v = v.nil? ? '' : v.strip
          case k
          when :Rows, :Size, :Status
            v = v.to_i
          when :Time
            v = v.to_f
          end
          row[k] = v
        end
        row[:status] = 'FAIL' if row[:Result] == 'ERROR' || row.fetch(:Status, 0) >= 400
        table.add_row(AdminUI::Row.make_row(table.columns, row)) unless row.empty?
      end
      table.add_row(AdminUI::Row.make_row(table.columns, row)) unless row.empty?
      table
    end

    def get_doc_page(doc)
      key = "uc3/mrt/mrt-admin-sinatra/docs/#{UC3::UC3Client.stack_name}/#{doc}"
      @s3_client.get_object(
        bucket: @bucket,
        key: key
      ).body.read
    rescue StandardError
      ''
    end

    def get_report_url(path)
      table = AdminUI::FilterTable.new(
        columns: [
          AdminUI::Column.new(:url, header: 'URL')
        ]
      )
      table.add_row(AdminUI::Row.make_row(table.columns, { url: get_report(path) }))
      table
    end

    def list_reports(path, show_url: false)
      table = AdminUI::FilterTable.new(
        columns: [
          AdminUI::Column.new(:path, header: 'Report Path'),
          AdminUI::Column.new(:download, header: 'Download'),
          AdminUI::Column.new(:url, header: 'URL'),
          AdminUI::Column.new(:created, header: 'Created'),
          AdminUI::Column.new(:size, header: 'Size')
        ]
      )
      resp = @s3_client.list_objects_v2({
        bucket: @report_bucket,
        prefix: path
      })
      resp.contents.each do |s3obj|
        row = {
          path: s3obj.key,
          download: {
            href: "/ops/s3-reports/retrieve?report=#{URI.encode_www_form_component(s3obj.key)}",
            value: 'Download'
          },
          created: date_format(s3obj.last_modified, convert_timezone: true),
          size: s3obj.size
        }
        if path == 'unit-tests/'
          row[:download] = {
            href: "/ops/s3-reports/unit-test-results?report=#{URI.encode_www_form_component(s3obj.key)}",
            value: 'Review'
          }
        else
          row[:download] = {
            href: "/ops/s3-reports/retrieve?report=#{URI.encode_www_form_component(s3obj.key)}",
            value: 'Download'
          }
        end
        if show_url
          row[:url] = {
            href: "/saved-reports/url?report=#{URI.encode_www_form_component(s3obj.key)}",
            value: 'URL'
          }
        end
        table.add_row(AdminUI::Row.make_row(table.columns, row))
      end
      table
    end
  end
end
