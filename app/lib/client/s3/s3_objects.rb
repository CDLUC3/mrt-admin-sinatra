# frozen_string_literal: true

require 'aws-sdk-s3'
require 'json-schema'
require_relative '../uc3_client'

# Scope custom code for UC3 to distinguish from 3rd party classes
module UC3S3
  # S3 Operations for Admin Tool
  class S3ObjectsClient < UC3::UC3Client
    def self.client
      UC3::UC3Client.clients.fetch(self.class.to_s, S3ObjectsClient.new)
    end

    def initialize
      opt = {}
      opt[:region] = 'us-west-2'
      unless ENV.fetch('S3ENDPOINT', '').empty?
        opt[:endpoint] = ENV.fetch('S3ENDPOINT', '')
        opt[:credentials] = Aws::Credentials.new(
          ENV.fetch('S3ACCESSKEY', ''),
          ENV.fetch('S3SECRETKEY', '')
        )
        opt[:force_path_style] = true unless ENV.fetch('S3ENDPOINT', '').empty?
        # minio defaults to us-east-1
        opt[:region] = ENV.fetch('S3REGION', 'us-east-1')
      end

      @s3_client = Aws::S3::Client.new(opt)
      @s3_presigner = Aws::S3::Presigner.new(client: @s3_client)
      super(enabled: !@s3_client.nil?)
    end

    def enabled
      !@s3_client.nil?
    end
  end
end
