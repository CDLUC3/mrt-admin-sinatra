# frozen_string_literal: true

require 'sinatra/base'
require_relative '../client/resources/instances'
require_relative '../client/resources/parameters'
require_relative '../client/resources/functions'
require_relative '../client/resources/elbs'
require_relative '../client/resources/buckets'
require_relative '../client/resources/ecs'
require_relative '../ui/context'

# custom sinatra routes
module Sinatra
  # client specific routes
  module UC3ResourcesRoutes
    def self.registered(app)
      app.get '/infra/instances' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Resources::InstancesClient.new.list_instances(request.params)
        )
      end

      app.get '/infra/parameters' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Resources::ParametersClient.new.list_parameters
        )
      end

      app.get '/infra/buckets' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Resources::BucketsClient.new.list_buckets
        )
      end

      app.get '/infra/functions' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Resources::FunctionsClient.new.list_functions
        )
      end

      app.get '/infra/elbs' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Resources::LoadBalancerClient.new.list_instances
        )
      end

      app.get '/infra/ecs/services/state' do
        table = UC3Resources::ServicesClient.new.list_services
        UC3::UC3Client.client.record_status(request.path, table.status)
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          table
        )
      end

      app.get '/infra/ecs/tasks/running' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Resources::ServicesClient.new.list_tasks
        )
      end

      app.get '/infra/ecs/tasks/scheduled' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Resources::ServicesClient.new.list_scheduled_tasks
        )
      end

      app.get '/infra/ecs/tasks/configured' do
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3Resources::ServicesClient.new.list_task_definitions
        )
      end

      app.post '/infra/ecs/redeploy/*' do |service|
        # https://github.com/CDLUC3/mrt-doc/issues/2905
        # java_service_send_stop_start(service, STOP_ENDPOINT) if %w[inventory audit replic].include?(service)

        UC3Resources::ServicesClient.new.redeploy_service(service)
        redirect '/infra/ecs/services/state'
      end

      app.post '/infra/ecs/retag-redeploy/*' do |service|
        # https://github.com/CDLUC3/mrt-doc/issues/2905
        # java_service_send_stop_start(service, STOP_ENDPOINT) if %w[inventory audit replic].include?(service)

        UC3Resources::ServicesClient.new.retag_and_redeploy_service(service)
        redirect '/infra/ecs/services/state'
      rescue StandardError => e
        { message: "Error redeploying service: #{e.message}" }.to_json
      end

      app.post '/infra/ecs/retag-deploy/*' do |service|
        # https://github.com/CDLUC3/mrt-doc/issues/2905
        # java_service_send_stop_start(service, STOP_ENDPOINT) if %w[inventory audit replic].include?(service)

        count = request.params.fetch('count', '1').to_i
        UC3Resources::ServicesClient.new.retag_and_redeploy_service(service, count: count)
        redirect '/infra/ecs/services/state'
      rescue StandardError => e
        { message: "Error redeploying service: #{e.message}" }.to_json
      end

      app.post '/infra/ecs/deploy/*' do |service|
        UC3Resources::ServicesClient.new.deploy_service(service)
        redirect '/infra/ecs/services/state'
      end

      app.post '/infra/ecs/stop/*' do |service|
        UC3Resources::ServicesClient.new.stop_service(service)
        redirect '/infra/ecs/services/state'
      end

      app.post '/infra/ecs/tasks/launch/*/*' do |service, label|
        UC3Resources::ServicesClient.new.run_service_task(service, label)
        redirect '/infra/ecs/tasks/running'
      end

      app.post '/infra/ecs/tasks/stop/*' do |id|
        UC3Resources::ServicesClient.new.stop_task(id)
        redirect '/infra/ecs/tasks/running'
      end

      app.post '/infra/ecs/scale-up/*' do |service|
        UC3Resources::ServicesClient.new.scale_up_service(service)
        redirect '/infra/ecs/services/state'
      end

      app.post '/infra/ecs/scale-down/*' do |service|
        UC3Resources::ServicesClient.new.scale_down_service(service)
        redirect '/infra/ecs/services/state'
      end

      app.get '/infra/ecs/ldap-status' do
        UC3Resources::ServicesClient.new.execute_command('/ldap-status.sh')
        sleep 30
        redirect '/ops/s3-reports/download?report=ldap/status.txt'
      end
    end
  end
  register UC3ResourcesRoutes
end
