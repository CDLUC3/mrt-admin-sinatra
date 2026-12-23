# frozen_string_literal: true

require 'sinatra/base'
require_relative '../client/s3/s3_versioned'

# custom sinatra routes
module Sinatra
  # client specific routes
  module UC3S3VersionedRoutes
    def self.registered(app)
      app.get '/ops/show-deleted-files/*' do |path|
        adminui_show_table(
          AdminUI::Context.new(request.path, request.params),
          UC3S3::S3VersionedClient.client.list_deleted_files(path: path.to_s)
        )
      end

      app.post '/ops/restore-deleted-object-version' do
        UC3S3::S3VersionedClient.client.restore_deleted_object_version(
          request.params.fetch('key', ''),
          request.params.fetch('version_id', '')
        ).to_json
      end
    end
  end
  register UC3S3VersionedRoutes
end
