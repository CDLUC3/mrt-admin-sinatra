# frozen_string_literal: true

require 'sinatra/base'
require_relative '../client/s3/config_objects'

# custom sinatra routes
module Sinatra
  # client specific routes
  module UC3S3Routes
    def self.registered(app)
      app.get '/merritt_manifest' do
        content_type :json
        UC3S3::ConfigObjectsClient.client.get_ecs_release_manifest.to_json
      end
    end
  end
  register UC3S3Routes
end
