# frozen_string_literal: true

require 'aws-sdk-s3'
require 'json-schema'
require_relative '../uc3_client'
require_relative 's3_objects'

# Scope custom code for UC3 to distinguish from 3rd party classes
module UC3S3
  # Query for repository images by tag
  class WorkflowObjectsClient < UC3S3::S3ObjectsClient
    MAINT_SCHEMA = 'https://merritt.uc3dev.cdlib.org/schemas/mrt-obj-maint-schema.yaml'

    def self.client
      UC3::UC3Client.clients.fetch(self.class.to_s, WorkflowObjectsClient.new)
    end

    def initialize
      @report_bucket = ENV.fetch('S3REPORT_BUCKET', 'mrt-reports')
      super(enabled: true)
    rescue StandardError => e
      # logger.error(e)
      super(enabled: false, message: e.to_s)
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

    def self.workflow_path
      "workflow/#{UC3::UC3Client.stack_name}/"
    end

    def obj_maint_schema
      uri = URI.parse(MAINT_SCHEMA)
      response = Net::HTTP.get_response(uri)
      YAML.safe_load(response.body)
    end

    def upload_workflow(dir, file, body: '')
      status = 'uploaded'
      message = ''

      begin
        JSON.parse(body)
        status = 'parsed'
      rescue JSON::ParserError
        begin
          jbody = YAML.safe_load(body)
          body = jbody.to_json
          status = 'parsed'
          message = 'YAML converted to JSON'
        rescue Psych::SyntaxError
          status = 'unparsable'
        end
      end

      if status == 'parsed'
        begin
          JSON::Validator.use_multi_json = false
          errors = JSON::Validator.fully_validate(obj_maint_schema, body)
          if errors.empty?
            status = 'validated'
          else
            status = 'invalid'
            message = errors.join('; ')
          end
        rescue JSON::Schema::SchemaError => e
          status = 'invalid'
          message = "Invalid schema: #{e.message}"
        rescue StandardError => e
          status = 'invalid'
          message = "Schema validation failed: #{e.message}"
        end
      end

      msg = message.length > 160 ? "#{message[0..160]}..." : message
      encmsg = Base64.strict_encode64(msg).to_s
      puts "encmsg: #{encmsg}"

      arg = {
        body: body,
        bucket: @report_bucket,
        key: "#{UC3S3::ConfigObjectsClient.workflow_path}#{dir}/#{file}",
        tagging: "state=#{status}&message=#{encmsg}"
      }

      @s3_client.put_object(arg)
    rescue StandardError => e
      logger.error("Error uploading workflow file #{file} to directory #{dir}: #{e}")
    end

    def worflow_dir_row(dir, count)
      {
        dir: {
          href: "/ops/object-maint-workflow/list/#{URI.encode_www_form_component(dir)}",
          value: dir
        },
        count: count
      }
    end

    def list_workflow_paths
      table = AdminUI::FilterTable.new(
        columns: [
          AdminUI::Column.new(:dir, header: 'Directory'),
          AdminUI::Column.new(:count, header: 'Count'),
          AdminUI::Column.new(:actions, header: 'Actions')
        ]
      )
      resp = @s3_client.list_objects_v2({
        bucket: @report_bucket,
        prefix: UC3S3::ConfigObjectsClient.workflow_path.to_s,
        delimiter: '/'
      })
      dirs = {}

      begin
        UC3Query::QueryClient.client.query('/ops/collections/list', {}).table_data.each do |row|
          dirs[row[:mnemonic]] = 0
        end
      rescue StandardError => e
        logger.error("Error retrieving collections list: #{e}")
      end

      resp.common_prefixes.each do |s3dir|
        dir = s3dir.prefix.gsub(UC3S3::ConfigObjectsClient.workflow_path, '').gsub(%r{/$}, '')
        resp = @s3_client.list_objects_v2({
          bucket: @report_bucket,
          prefix: s3dir.prefix
        })
        dirs[dir] = resp.contents.size
      end

      dirs.sort.each do |dir, count|
        next if count.zero?

        row = worflow_dir_row(dir, count)
        table.add_row(AdminUI::Row.make_row(table.columns, row))
      end

      dirs.sort.each do |dir, count|
        next unless count.zero?

        row = worflow_dir_row(dir, count)
        table.add_row(AdminUI::Row.make_row(table.columns, row))
      end
      table
    end

    def list_workflows(path)
      table = AdminUI::FilterTable.new(
        columns: [
          AdminUI::Column.new(:file, header: 'File'),
          AdminUI::Column.new(:download, header: 'Download'),
          AdminUI::Column.new(:state, header: 'State'),
          AdminUI::Column.new(:message, header: 'Message'),
          AdminUI::Column.new(:created, header: 'Created'),
          AdminUI::Column.new(:size, header: 'Size'),
          AdminUI::Column.new(:actions, header: 'Actions')
        ],
        description: %(<button data="#{path}" id="upload-maint-workflow">Upload Workflow</button>)
      )
      resp = @s3_client.list_objects_v2({
        bucket: @report_bucket,
        prefix: "#{UC3S3::ConfigObjectsClient.workflow_path}#{path}"
      })
      resp.contents.each do |s3obj|
        patharr = s3obj.key.gsub(UC3S3::ConfigObjectsClient.workflow_path, '').split('/')
        dir = ''
        dir = patharr.shift if patharr.length > 1
        file = patharr.join('/')

        tags = {}
        @s3_client.get_object_tagging({
          bucket: @report_bucket,
          key: s3obj.key
        }).tag_set.each do |tag|
          tags[tag.key] = tag.value
        end

        encmsg = tags.fetch('message', '')
        message = ''
        begin
          message = Base64.strict_decode64("#{encmsg}==") unless encmsg.empty?
        rescue ArgumentError => e
          logger.error("Error decoding message for workflow file #{file} in directory #{dir}: #{e}")
          message = encmsg
        end

        row = {
          dir: dir,
          file: file,
          state: tags.fetch('state', '-'),
          message: message,
          download: [
            {
              href: "/ops/s3-reports/retrieve?report=#{URI.encode_www_form_component(s3obj.key)}",
              value: 'Download'
            },
            {
              href: "/ops/s3-reports/inline?report=#{URI.encode_www_form_component(s3obj.key)}",
              value: 'View'
            },
            {
              href: "/ops/s3-reports/inline-yaml?report=#{URI.encode_www_form_component(s3obj.key)}",
              value: 'View as YAML'
            }
          ],
          created: date_format(s3obj.last_modified, convert_timezone: true),
          size: s3obj.size
        }
        table.add_row(AdminUI::Row.make_row(table.columns, row))
      end
      table
    end
  end
end
