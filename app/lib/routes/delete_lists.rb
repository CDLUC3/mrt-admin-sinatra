# frozen_string_literal: true

require 'sinatra/base'
require_relative '../client/s3/config_objects'
require_relative '../url_util'

# custom sinatra routes
module Sinatra
  # client specific routes
  module UC3DeleteListsRoutes
    def delete_object(ark, nodenum = '')
      raise 'Delete Not allowed' if UC3Query::QueryResolvers.object_delete_disabled?

      steps = []
      fail = false

      return { message: 'An ark is required for delete_object' } if ark.empty?

      if nodenum.empty?
        urlparams = {}
        urlparams['ark'] = ark
        UC3Query::QueryClient.client.run_query('/queries/misc/primary_node', urlparams).each do |row|
          nodenum = row['nodenum'].to_s
        end
      end

      return { message: "A primary node number was not found for #{ark}" } if nodenum.empty?

      arkenc = CGI.escape(ark)

      delete_url = "#{replic_host}/deletesecondary/#{arkenc}?t=json"

      if UC3UrlUtil.delete_url_resp(delete_url).code.to_i == 200
        steps << 'Delete of replicated copies'
      else
        steps << 'FAIL: Delete of replicated copies'
        fail = true
      end

      delete_url = "#{store_host}/content/#{nodenum}/#{arkenc}?t=json"

      if UC3UrlUtil.delete_url_resp(delete_url).code.to_i == 200
        steps << 'Delete of primary copy'
      else
        steps << 'FAIL: Delete of primary copy'
        fail = true
      end

      delete_url = "#{inventory_host}/object/#{arkenc}?t=json"

      if UC3UrlUtil.delete_url_resp(delete_url).code.to_i == 200
        steps << 'Delete of inventory'
      else
        steps << 'FAIL: Delete of inventory'
        fail = true
      end

      delete_url = "#{inventory_host}/primary/#{arkenc}?t=json"

      if UC3UrlUtil.delete_url_resp(delete_url).code.to_i == 200
        steps << 'Delete of local id'
      else
        steps << 'FAIL: Delete of localid'
        fail = true
      end

      if fail
        { message: "#{ark}: FAIL: (#{steps.join('; ')})" }
      else
        params = {}
        params['ark'] = ark
        UC3Query::QueryClient.client.query_update('/queries-update/log-delete', params)
        { message: "#{ark}: SUCCESS: (#{steps.join('; ')})" }
      end
    rescue StandardError => e
      { message: "Exception in delete_object for #{ark}: #{e}" }
    end

    def self.registered(app)
      app.post '/ops/inventory/delete' do
        raise 'Delete Not allowed' if UC3Query::QueryResolvers.object_delete_disabled?

        nodenum = request.params.fetch('node_number', '')
        ark = request.params.fetch('ark', '')

        content_type :json
        delete_object(ark, nodenum).to_json
      rescue StandardError => e
        { message: "FAIL: (#{e})" }.to_json
      end

      app.get '/ops/inventory/delete-lists' do
        table = UC3S3::DeleteListsClient.client.review_delete_lists
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          table
        )
      end

      app.get '/ops/inventory/list-delete-lists' do
        content_type :json
        UC3S3::DeleteListsClient.client.list_delete_lists.to_json
      end

      app.get '/ops/inventory/delete-lists/*' do |list_name|
        table = UC3S3::DeleteListsClient.client.review_delete_list(list_name)
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          table
        )
      end

      app.get '/ops/inventory/delete-list/*' do |list_name|
        content_type :json
        UC3S3::DeleteListsClient.client.get_delete_list(list_name).to_json
      end

      app.post '/test/purge/*' do |mnemonic|
        raise 'Collection purge not allowed' if UC3Query::QueryResolvers.collection_purge_disabled?

        urlparams = {}
        urlparams['count'] = [250, request.params.fetch('count', '50').to_i].min
        urlparams['mnemonic'] = mnemonic
        urlparams['days'] = request.params.fetch('days', '3').to_i
        resp = UC3Query::QueryClient.client.run_query('/queries/misc/purgable_arks', urlparams).map do |row|
          delete_object(row['ark'], row['nodenum'].to_s)
        end
        logger.info(resp)
        resp.to_json
      end
    end
  end
  register UC3DeleteListsRoutes
end
