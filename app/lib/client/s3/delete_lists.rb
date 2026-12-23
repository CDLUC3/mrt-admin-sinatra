# frozen_string_literal: true

require 'aws-sdk-s3'
require 'json-schema'
require_relative '../uc3_client'
require_relative 'config_objects'

# Scope custom code for UC3 to distinguish from 3rd party classes
module UC3S3
  # Query for repository images by tag
  class DeleteListsClient < ConfigObjectsClient
    MAX_DELETE_DETAILS = 25

    def self.client
      UC3::UC3Client.clients.fetch(self.class.to_s, DeleteListsClient.new)
    end

    def get_delete_lists
      prefix = "uc3/mrt/mrt-object-delete-files/#{UC3::UC3Client.stack_name_brief}/"
      resp = @s3_client.list_objects_v2({
        bucket: @bucket,
        prefix: prefix
      })
      data = []
      resp.contents.each do |s3obj|
        body = @s3_client.get_object({
          bucket: @bucket,
          key: s3obj.key
        }).body.read
        doc = YAML.safe_load(body, symbolize_names: true, permitted_classes: [Date])
        path = s3obj.key.gsub(/^#{prefix}/, '')
        next if doc.fetch(:completed, true)

        next unless doc.fetch(:stack, '') == UC3::UC3Client.stack_name

        data << {
          path: path,
          reason: doc.fetch(:reason, 'N/A'),
          date: doc.fetch(:date, 'N/A'),
          count: doc.fetch(:objects, []).size,
          review: { href: "delete-lists/#{URI.encode_www_form_component(path)}", value: 'Review' },
          json: { href: "delete-list/#{URI.encode_www_form_component(path)}", value: 'JSON' }
        }
      end
      data
    end

    def list_delete_lists
      get_delete_lists.map do |row|
        row[:path]
      end
    end

    def review_delete_lists
      table = AdminUI::FilterTable.new(
        columns: [
          AdminUI::Column.new(:path, header: 'File Path'),
          AdminUI::Column.new(:reason, header: 'Reason'),
          AdminUI::Column.new(:date, header: 'Date'),
          AdminUI::Column.new(:count, header: 'Count'),
          AdminUI::Column.new(:review, header: 'Review'),
          AdminUI::Column.new(:json, header: 'JSON')
        ],
        description:
          'This page lists the ' \
          '[delete lists](https://github.com/CDLUC3/mrt-doc-private/tree/main/object-delete-files) ' \
          'that have been generated for this stack ([Simple List](/ops/inventory/list-delete-lists)).' \
          "\n\nThese lists are published to an S3 bucket for processing." \
          "\n\nTo process a delete list, use the following command in a merritt-ops session for this stack:" \
          "\n\n[Create a merritt-ops session for this stack](/#create-ops)" \
          "\n\n```" \
          "\n/run-delete-list.sh <<file path>>" \
          "\n```"
      )

      get_delete_lists.each do |row|
        table.add_row(AdminUI::Row.make_row(table.columns, row))
      end
      table
    end

    def get_delete_list(list_name)
      body = @s3_client.get_object({
        bucket: @bucket,
        key: "uc3/mrt/mrt-object-delete-files/#{UC3::UC3Client.stack_name_brief}/#{list_name}"
      }).body.read
      doc = YAML.safe_load(body, symbolize_names: true, permitted_classes: [Date])

      return { message: 'Delete list iscompleted' } if doc.fetch(:completed, true)

      unless doc.fetch(:stack, '') == UC3::UC3Client.stack_name
        return { message: "Delete list is for stack #{doc.fetch(:stack, '')}" }
      end

      doc.fetch(:objects, []).map do |ark|
        ark
      end
    end

    def review_delete_list(list_name)
      arks = get_delete_list(list_name)

      cols = []
      cols << AdminUI::Column.new(:ark, header: 'Ark')
      if arks.size <= MAX_DELETE_DETAILS
        cols << AdminUI::Column.new(:mnemonics, header: 'Mnemonics')
        cols << AdminUI::Column.new(:created, header: 'Created')
        cols << AdminUI::Column.new(:erc_what, header: 'ERC What')
        cols << AdminUI::Column.new(:billable_size, header: 'Billable Size')
        cols << AdminUI::Column.new(:file_count, header: 'File Count')
      end

      table = AdminUI::FilterTable.new(
        columns: cols,
        description:
          "This page lists the objects in the delete list: `#{list_name}`" \
          "\n\nIf the delete list has more than #{MAX_DELETE_DETAILS} objects, only the ark will be returned." \
          "\n\nTo process this delete list, use the following command in a merritt-ops session for this stack:" \
          "\n\n[Create a merritt-ops session for this stack](/#create-ops)" \
          "\n\n```" \
          "\n/run-delete-list.sh #{list_name}" \
          "\n```"
      )

      return table unless arks.is_a?(Array)

      arks.each do |ark|
        row = {
          ark: {
            href: "/queries/repository/object-ark?ark=#{CGI.escape(ark)}",
            value: ark
          }
        }
        if arks.size <= MAX_DELETE_DETAILS
          urlparams = {}
          urlparams['ark'] = ark
          UC3Query::QueryClient.client.run_query('/queries/repository/object-ark',
            urlparams).each do |result|
            row[:mnemonics] = result.fetch('mnemonics', '')
            row[:created] = result.fetch('created', '')
            row[:erc_what] = result.fetch('erc_what', '')
            row[:billable_size] = result.fetch('billable_size', '0').to_i
            row[:file_count] = result.fetch('file_count', '0').to_i
          end
        end
        table.add_row(AdminUI::Row.make_row(table.columns, row))
      end
      table
    end
  end
end
