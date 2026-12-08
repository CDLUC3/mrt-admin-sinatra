# frozen_string_literal: true

require 'sinatra/base'
require 'sinatra/contrib'
require 'uri'
require_relative '../client/query/query'
require_relative '../client/query/query_resolvers'
require_relative '../ui/context'

# custom sinatra routes
module Sinatra
  # client specific routes
  module UC3QueryRoutes
    def self.registered(app)
      app.get '/querylist/arklist' do
        return erb :arklist_query, layout: :page_layout, locals: {
          context: AdminUI::Context.new(request.path, request.params)
        }
      end

      app.get '/querylist/locidlist' do
        return erb :locidlist_query, layout: :page_layout, locals: {
          context: AdminUI::Context.new(request.path, request.params)
        }
      end

      app.get '/querylist/idlist' do
        values = request.params.fetch('idlist', '').split(',').map(&:strip).reject(&:empty?)
        values = [-1] if values.empty?
        request.params['idlist'] = values
        placeholders = (['?'] * values.length).join(', ')
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query(
            '/querylist/idlist',
            request.params,
            template_map: { placeholders: placeholders }
          )
        )

        request.params.fetch('arklist')
      end

      app.post '/querylist/arklist' do
        values = request.params.fetch('arklist', '').split("\n").map(&:strip).reject(&:empty?)
        redirect '/querylist/arklist' if values.empty?
        request.params['arklist'] = values
        placeholders = (['?'] * values.length).join(', ')
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query(
            '/querylist/arklist',
            request.params,
            template_map: { placeholders: placeholders }
          )
        )

        request.params.fetch('arklist')
      end

      app.post '/querylist/locidlist' do
        values = request.params.fetch('locidlist', '').split("\n").map(&:strip).reject(&:empty?)
        redirect '/querylist/locidlist' if values.empty?
        request.params['locidlist'] = values
        placeholders = (['?'] * values.length).join(', ')
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query(
            '/queries/locidlist',
            request.params,
            template_map: { placeholders: placeholders }
          )
        )

        request.params.fetch('locidlist')
      end

      app.get '/queries/repository' do
        adminui_show_none(
          AdminUI::Context.new(request.path, request.params, show_formats: false)
        )
      end

      app.get '/queries/consistency' do
        adminui_show_none(
          AdminUI::Context.new(request.path, request.params, show_formats: false)
        )
      end

      [
        '/queries/repository/object*',
        '/queries/*/objlist',
        '/ops/*/objlist',
        '/queries/recent/objects'
      ].each do |path|
        app.get path do
          adminui_show_table(
            AdminUI::Context.new(request.path, request.params),
            UC3Query::QueryClient.client.query(
              request.path,
              request.params,
              resolver: UC3Query::QueryResolvers.method(:obj_info_resolver),
              dispcols: %w[
                inv_object_id ark actions version_number mnemonics metadata local_ids created size_gb
                file_count
              ]
            ),
            erb: :tables,
            aux_tables: [
              UC3Query::QueryClient.client.query(
                request.path,
                request.params,
                sqlsym: :repl_sql,
                resolver: UC3Query::QueryResolvers.method(:obj_node_resolver),
                dispcols: %w[role actions description created replicated unverified last_verified version_number]
              ),
              UC3Query::QueryClient.client.query(
                request.path,
                request.params,
                resolver: UC3Query::QueryResolvers.method(:file_info_resolver),
                sqlsym: :files_sql,
                dispcols: %w[number source pathname full_size created nodelist unverified actions]
              )
            ]
          )
        end
      end

      app.post '/queries/update-billing' do
        UC3Query::QueryClient.client.update_billing
        content_type :json
        { message: 'udpate_billing complete' }.to_json
      end

      app.get '/queries/recent/ingests/today' do
        redirect "/queries/recent/ingests?date=#{Date.today.strftime('%Y-%m-%d')}"
      end

      app.get '/ops/db-queue/processes' do
        request.params['user'] = UC3Query::QueryClient.client.username
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query(
            request.path,
            request.params,
            resolver: UC3Query::QueryResolvers.method(:ip_resolver)
          )
        )
      end

      app.get '/queries/content/mnemonic/*' do
        if request.params.key?('mnemonic')
          result = UC3Query::QueryClient.client.query(request.path, request.params)

          if result.is_a?(AdminUI::FilterTable)
            adminui_show_table(
              AdminUI::Context.new(request.path, request.params),
              result
            )
          else
            redirect '/saved-reports/list'
          end
        else
          adminui_show_table(
            AdminUI::Context.new(request.path, request.params),
            UC3Query::QueryClient.client.query('/queries/collections/choose', request.params)
          )
        end
      end

      [
        '/queries/repository/campus/invoices',
        '/queries/repository/campus/owners',
        '/queries/repository/mimes/campus',
        '/queries/repository/mimes/group'
      ].each do |path|
        app.get path do
          adminui_show_none(
            AdminUI::Context.new(path, request.params, show_formats: false)
          )
        end
      end

      app.get '/queries/repository/campus/invoices/*/*' do
        request.params['year'] = params[:splat][0]
        request.params['campus'] = params[:splat][1]

        if request.params['campus'].to_s.empty?
          adminui_show_none(
            AdminUI::Context.new(request.path, request.params, show_formats: false)
          )
        else
          adminui_show_table(
            AdminUI::Context.new(request.path, request.params),
            UC3Query::QueryClient.client.query('/queries/repository/campus/invoices', request.params)
          )
        end
      end

      app.get '/queries/repository/campus/owners/*/*' do
        request.params['year'] = params[:splat][0]
        request.params['campus'] = params[:splat][1]

        if request.params['campus'].to_s.empty?
          adminui_show_none(
            AdminUI::Context.new(request.path, request.params, show_formats: false)
          )
        else
          adminui_show_table(
            AdminUI::Context.new(request.path, request.params),
            UC3Query::QueryClient.client.query('/queries/repository/campus/owners', request.params)
          )
        end
      end

      app.get '/queries/repository/mimes/campus/*' do
        request.params['campus'] = params[:splat][0]
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query('/queries/repository/mimes/campus', request.params)
        )
      end

      app.get '/queries/repository/mimes/group/all' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query(request.path, request.params)
        )
      end

      app.get '/queries/repository/mimes/group/*' do
        request.params['group'] = params[:splat][0]
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query('/queries/repository/mimes/group', request.params)
        )
      end

      app.get '/queries/**' do
        request.params[:term] = URI.decode_www_form_component(request.params[:term]) if request.params.key?(:term)

        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query(request.path, request.params)
        )
      end

      app.get '/ops/db-queue/audit/active-batches' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query(request.path, request.params),
          erb: :audit_batches_table,
          locals: {
            hours: [24, 48]
          }
        )
      end

      app.post '/queries-update/storage-maints/batch-update-status' do
        request.params.fetch('idlist', '').split(',') do |id|
          cparams = {}
          cparams['maint_id'] = id
          cparams['status'] = request.params['status']
          UC3Query::QueryClient.client.query_update(
            '/queries-update/storage-maints/update-status', cparams
          )
        end
        redirect request.referrer
      end

      app.post '/queries-update/storage-maints/batch-flag-unittest' do
        UC3Query::QueryClient.client.query_update(
          '/queries-update/storage-maints/batch-flag-unittest', request.params
        )
        redirect request.referrer
      end

      app.post '/queries-update/audit/active-batches-clear' do
        UC3Query::QueryClient.client.query_update(request.path, request.params)
        redirect request.referrer
      end

      app.post '/queries-update/storage-nodes/add' do
        res = UC3Query::QueryClient.client.query_update(request.path, request.params)
        if res.fetch(:status, 'FAIL') == 'OK'
          UC3Query::QueryClient.client.query_update('/queries-update/storage-nodes/trigger-replication',
            request.params)
        end
        redirect request.referrer
      end

      app.post '/queries-update/**' do
        content_type :json
        UC3Query::QueryClient.client.query_update(request.path, request.params).to_json
      end

      app.get '/ops/collections/storage-node-config/**' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query(
            '/ops/collections/storage-node-config/collection',
            request.params,
            resolver: UC3Query::QueryResolvers.method(:single_collection_nodes_resolver),
            dispcols: %w[role node_number description access_mode count total pct_complete actions]
          ),
          erb: :coll_node_table,
          locals: {
            nodes: get_nodes,
            inv_collection_id: request.params.fetch('inv_collection_id', '-1'),
            mnemonic: request.params.fetch('mnemonic', 'coll'),
            primary: request.params.fetch('primary', '-1')
          }
        )
      end

      app.get '/ops/collections/storage-node-config' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query(
            request.path,
            request.params,
            resolver: UC3Query::QueryResolvers.method(:collections_nodes_resolver)
          )
        )
      end

      app.get '/ops/storage/scans' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query(
            request.path,
            request.params,
            resolver: UC3Query::QueryResolvers.method(:storage_scan_resolver),
            dispcols: %w[
              nodedesc scan_status created num_review num_deletes num_holds num_maints
              keys_processed percent_complete actions
]
          ),
          erb: :storage_scan_table
        )
      end

      app.get '/ops/storage/scans/review*' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query(
            request.path,
            request.params,
            resolver: UC3Query::QueryResolvers.method(:storage_scan_review_resolver),
            dispcols: %w[
              maint_id s3key_annotated maint_type maint_status note actions
]
          ),
          erb: :storage_scan_review_table,
          locals: {
            status: request.params.fetch('status', ''),
            node_number: request.params.fetch('node_number', 0),
            storage_mgt_disabled: UC3Query::QueryResolvers.storage_mgt_disabled?
          }
        )
      end

      app.get '/ops/storage/scans/csvfile' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query(
            request.path,
            request.params,
            resolver: UC3Query::QueryResolvers.method(:storage_scan_csv_resolver),
            dispcols: %w[
              node_number maint_id key_ark key_ver key_folder key_file maint_type
              file_created size maint_status note new_status new_note
]
          )
        )
      end

      app.get '/ops/db-queue/audit/counts-by-state' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query(
            request.path,
            request.params,
            resolver: UC3Query::QueryResolvers.method(:audit_status_resolver)
          )
        )
      end

      app.get '/ops/collections/list' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query(
            request.path,
            request.params,
            resolver: UC3Query::QueryResolvers.method(:collections_resolver)
          )
        )
      end

      [
        '/ops/db-queue/**',
        '/ops/storage/scans/**'
      ].each do |path|
        app.get path do
          adminui_show_table(
            AdminUI::Context.new(request.path, request.params),
            UC3Query::QueryClient.client.query(request.path, request.params)
          )
        end
      end

      # This should be a post request, but it is easier to automate as a consistency check if it is done as a get
      app.get '/ops/db-queue-update/audit/reset-new-ucb-content' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.reset_new_ucb_content(request.path, request.params)
        )
      end

      app.get '/ops/collections/db/**' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query(request.path, request.params)
        )
      end

      app.get '/ops/storage/db/**' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Query::QueryClient.client.query(request.path, request.params)
        )
      end

      app.post '/search' do
        term = URI.encode_www_form_component(params[:search])
        case params[:search_type]
        when 'inv_object_id'
          redirect "/queries/repository/object?inv_object_id=#{term}"
        when 'ark'
          redirect "/queries/repository/object-ark?ark=#{term}"
        when 'localid'
          redirect "/queries/repository/objects-localid?localid=#{term}"
        when 'erc_who'
          redirect "/queries/repository/objects-erc-who?term=#{term}"
        when 'erc_what'
          redirect "/queries/repository/objects-erc-what?term=#{term}"
        when 'erc_when'
          redirect "/queries/repository/objects-erc-when?term=#{term}"
        when 'filename'
          redirect "/queries/repository/objects-by-filename?term=#{term}"
        when 'container'
          redirect "/queries/repository/objects-by-container?term=#{term}"
        when 'arklist'
          redirect '/querylist/arklist'
        when 'locidlist'
          redirect '/querylist/locidlist'
        end
      end
    end
  end
  register UC3QueryRoutes
end
