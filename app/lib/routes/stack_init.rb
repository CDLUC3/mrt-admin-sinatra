# frozen_string_literal: true

require 'sinatra/base'
require 'benchmark'
require 'aws-sdk-servicediscovery'
require_relative '../ui/context'
require_relative '../url_util'

# custom sinatra routes
module Sinatra
  # client specific routes
  module StackInitRoutes
    def self.registered(app)
      app.post '/stack-init' do
        content_type :json
        stack_init.to_json
      end

      app.post '/collections-init' do
        content_type :json
        collections_init.to_json
      end

      app.post '/test/load/data' do
        test_data_dir = "#{UC3::FileSystemClient::ROOTDIR}/ingest/test-data"
        `mkdir -p #{test_data_dir}`
        sample_data = 'https://raw.githubusercontent.com/CDLUC3/mrt-doc/refs/heads/main/sampleFiles/'
        %w[merritt_demo cdl_dryaddev escholarship terry_test].each do |mnemonic|
          [
            { type: 'container-batch-manifest', file: 'sampleBatchOfContainers.checkm' },
            { type: 'object-manifest', file: 'sampleBatchOfFiles.checkm' },
            { type: 'batch-manifest', file: 'sampleBatchOfManifests.checkm' },
            { type: 'container', file: 'jazzbears.zip' },
            { type: 'file', file: 'bigHunt2.jpg' }
          ].each do |subm|
            file = "#{test_data_dir}/#{subm[:file]}"
            url = "#{sample_data}/#{subm[:file]}"
            `curl -L -o #{file} #{url} 2>/dev/null` unless File.exist?(file)
            load_test_file_to_merritt(file, subm[:type], mnemonic)
            sleep 5
          end
        end
        redirect '/ops/zk/ingest/jobs-by-collection'
      end
    end

    def load_test_file_to_merritt(file, type, mnemonic)
      logger.info("Loading #{file} to #{mnemonic} #{ui_host}/object/update")

      puts `curl -H 'Accept: application/json' \
        -F 'file=@#{file}' \
        -F 'title=#{type}: #{file}' \
        -F 'submitter=merritt-test' \
        -F 'responseForm=xml' \
        -F 'profile=#{mnemonic}_content' \
        --user 'merritt-test:password' #{ui_host}/object/update
      `
    end

    def stack_init
      UC3::FileSystemClient.client.cleanup_ingest_folders
      resp = []
      r = UC3UrlUtil.post_url("#{inventory_host}/admin/init")
      begin
        resp << ::JSON.parse(r)
      rescue StandardError => e
        resp << { action: 'Inventory Init', error: e.to_s }
      end
      collections_init.each do |r|
        resp << r
      end

      qc = UC3Query::QueryClient.client
      if !qc.nil? && qc.enabled
        begin
          if qc.run_query('/init/check-nodes').empty?
            qc.query_update('/init/create-nodes', purpose: 'Add Test Storage Nodes')
            resp << { action: 'Add test storage nodes', result: 'success' }
          else
            resp << { action: 'Add test storage nodes', result: 'skipped - already exists' }
          end

          if qc.run_query('/init/check-node-counts').empty?
            qc.query_update('/init/create-node-counts', purpose: 'Add Test Storage Node Counts')
            resp << { action: 'Add test storage node counts', result: 'success' }
          else
            resp << { action: 'Add test storage node counts', result: 'skipped - already exists' }
          end
        rescue StandardError => e
          resp << { action: 'Add test storage node and node counts', error: e.to_s }
        end
      end
      resp
    end

    def collections_init
      resp = []
      [
        { ark: 'ark:/13030/m5rn35s8', name: 'Merritt Demo', mnemonic: 'merritt_demo', public: true },
        { ark: 'ark:/13030/m5qv8jks', name: 'cdl_dryaddev', mnemonic: 'cdl_dryaddev', public: true },
        { ark: 'ark:/13030/m5154f09', name: 'escholarship', mnemonic: 'escholarship', public: true },
        { ark: 'ark:/13030/99999999', name: 'Terry Test', mnemonic: 'terry_test', public: true }
      ].each do |c|
        r = UC3S3::ConfigObjectsClient.client.add_collection(
          c[:ark], c[:name], c[:mnemonic], public: c.fetch(:public, false)
        )
        begin
          resp << ::JSON.parse(r.body)
        rescue StandardError => e
          resp << { action: "Create Collection #{c[:name]}", error: e.to_s }
        end
        begin
          params = {}
          params['ark'] = c[:ark]
          r = UC3Query::QueryClient.client.query_update(
            '/init/create-collection-nodes',
            params,
            purpose: "Create Storage Nodes for Collection #{c[:ark]}"
          )
          resp << r
        rescue StandardError => e
          resp << { action: "Create Storage Nodes for Collection #{c[:name]}", error: e.to_s }
        end
      end
      resp
    end
  end

  register StackInitRoutes
end
