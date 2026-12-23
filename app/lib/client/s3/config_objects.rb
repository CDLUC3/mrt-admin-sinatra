# frozen_string_literal: true

require 'aws-sdk-s3'
require 'json-schema'
require_relative '../uc3_client'
require_relative 's3_objects'

# Scope custom code for UC3 to distinguish from 3rd party classes
module UC3S3
  # Query for repository images by tag
  class ConfigObjectsClient < UC3::S3ObjectsClient
    def self.client
      UC3::UC3Client.clients.fetch(self.class.to_s, ConfigObjectsClient.new)
    end

    def initialize
      super
      @config_objects = {}
      begin
        @prefix = ENV.fetch('S3CONFIG_PREFIX', 'uc3/mrt/mrt-ingest-profiles/')
        @bucket = ENV.fetch('S3CONFIG_BUCKET', 'mrt-config')

        resp = @s3_client.get_object(
          bucket: @bucket,
          key: "#{@prefix}index.yaml"
        )
        @config_objects = YAML.safe_load(resp.body.read, symbolize_names: true)
      rescue StandardError => e
        # logger.error(e)
        raise "Unable to load configuration data from S3: #{e}"
      end
      super(enabled: !@config_objects.empty?)
    rescue StandardError => e
      # logger.error(e)
      super(enabled: false, message: e.to_s)
    end

    def enabled
      !@config_objects.empty?
    end

    def storage_node_for_mnemonic(mnemonic)
      key = :"#{mnemonic}_content"
      @config_objects.fetch(key, {}).fetch(:StorageNode, '')
    end

    def save_config(path, body, content_type: nil)
      arg = {
        body: body,
        bucket: @bucket,
        key: path
      }
      arg[:content_type] = content_type unless content_type.nil?
      @s3_client.put_object(arg)
    end

    def get_config(path)
      arg = {
        bucket: @bucket,
        key: path
      }
      @s3_client.get_object(arg).body.read
    end

    def get_ecs_release_manifest
      resp = @s3_client.get_object(
        bucket: @bucket,
        key: 'uc3/mrt/mrt-ecs-manifest/ecs-release-manifest.yaml'
      )
      YAML.safe_load(resp.body.read)
    rescue StandardError => e
      logger.error("Error retrieving ECS release manifest: #{e}")
      { manifest: 'Not Found' }
    end

    def get_ecs_release_manifest_deploy_tags(reposhort)
      tags = []
      tagmap = get_ecs_release_manifest.fetch('ecs-tagmap', {})
      tagmap.fetch(reposhort, {}).each_value do |tag|
        tags << tag
      end
      tags.uniq
    end

    def get_ecs_release_manifest_repo_map(repo)
      get_ecs_release_manifest.fetch('ecs-tagmap', {}).fetch(repo, {})
    end

    def get_ecs_release_manifest_stack_tag(repo)
      get_ecs_release_manifest_repo_map(repo).fetch(UC3::UC3Client.stack_name, '')
    end

    def get_release_manifest_deploy_tags(reposhort)
      # no longer have a different set of deploy tags for EC2
      get_ecs_release_manifest_deploy_tags(reposhort)
    end
  end
end
