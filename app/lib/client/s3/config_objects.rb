# frozen_string_literal: true

require 'aws-sdk-s3'
require 'json-schema'
require_relative '../uc3_client'

# Scope custom code for UC3 to distinguish from 3rd party classes
module UC3S3
  # Query for repository images by tag
  class ConfigObjectsClient < UC3::UC3Client
    MAX_DELETE_DETAILS = 25
    MAINT_SCHEMA = 'https://merritt.uc3dev.cdlib.org/schemas/mrt-obj-maint-schema.yaml'

    def self.client
      UC3::UC3Client.clients.fetch(self.class.to_s, ConfigObjectsClient.new)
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

      @config_objects = {}
      begin
        @s3_client = Aws::S3::Client.new(opt)
        @s3_presigner = Aws::S3::Presigner.new(client: @s3_client)
        @prefix = ENV.fetch('S3CONFIG_PREFIX', 'uc3/mrt/mrt-ingest-profiles/')
        @bucket = ENV.fetch('S3CONFIG_BUCKET', 'mrt-config')
        @report_bucket = ENV.fetch('S3REPORT_BUCKET', 'mrt-reports')

        resp = @s3_client.get_object(
          bucket: @bucket,
          key: "#{@prefix}index.yaml"
        )
        @config_objects = YAML.safe_load(resp.body.read, symbolize_names: true)
      rescue StandardError => e
        # logger.error(e)
        raise "Unable to load configuration data from S3: #{e}"
      end

      @ezidconf = UC3::UC3Client.lookup_map_by_filename(
        'app/config/mrt/ezid.lookup.yml',
        key: ENV.fetch('configkey', 'default'),
        symbolize_names: true
      )
      super(enabled: !@config_objects.empty?)
    rescue StandardError => e
      # logger.error(e)
      super(enabled: false, message: e.to_s)
    end

    def enabled
      !@config_objects.empty?
    end

    def notification_map
      @config_objects.each_with_object({}) do |(key, value), map|
        map[key] = value[:Notification] if value[:Notification]
      end
    end

    def storage_node_for_mnemonic(mnemonic)
      key = :"#{mnemonic}_content"
      @config_objects.fetch(key, {}).fetch(:StorageNode, '')
    end

    def list_profiles
      table = AdminUI::FilterTable.new(
        columns: [
          AdminUI::Column.new(:key, header: 'Profile Link'),
          AdminUI::Column.new(:Match, header: 'ProfileId Matches'),
          AdminUI::Column.new(:Owner, header: 'Owner'),
          AdminUI::Column.new(:StorageNode, header: 'StorageNode'),
          AdminUI::Column.new(:Priority, header: 'Priority'),
          AdminUI::Column.new(:ProfileDescription, header: 'ProfileDescription'),
          AdminUI::Column.new(:CallbackURL, header: 'CallbackURL'),
          AdminUI::Column.new(:error, header: 'Error')
        ]
      )
      return table unless enabled

      @config_objects.each do |key, value|
        value[:key] = {
          value: key,
          href: "/ops/collections/management/profiles/#{key}"
        }
        table.add_row(AdminUI::Row.make_row(table.columns, value))
      end
      table
    end

    def get_profile(profile)
      resp = @s3_client.get_object(
        bucket: @bucket,
        key: "#{@prefix}#{profile}"
      )
      resp.body.read
    rescue StandardError => e
      e.to_s
    end

    def make_profile(params, ark: 'ark:/13030/mintme')
      resp = @s3_client.get_object(
        bucket: @bucket,
        key: "#{@prefix}TEMPLATE-PROFILE"
      )
      profile = resp.body.read
      profile.gsub!('${ARK}', ark)
      profile.gsub!('${NAME}', "#{params.fetch('name', '')}_content")
      profile.gsub!('${CONTEXT}', params.fetch('name', ''))
      profile.gsub!('${COLLECTION}', ark)
      profile.gsub!('${DESCRIPTION}', params.fetch('description', ''))
      profile.gsub!('${OWNER}', params.fetch('owner', ''))
      notsub = ''
      params.fetch('notifications', '').split(',').each_with_index do |n, i|
        notsub += "Notification.#{i + 1}: #{n.strip}\n"
      end
      profile.gsub!(/^Notification\..*$/, notsub.strip)
      now = Time.now.strftime('%Y-%m-%dT%H:%M:%S%z')
      profile.gsub!('${CREATIONDATE}', now)
      profile.gsub!('${MODIFICATIONDATE}', now)
      profile.gsub!('${STORAGENODE}', params.fetch('primarynode', ''))
      profile
    rescue StandardError => e
      e.to_s
    end

    def mint_sla_url
      "#{@ezidconf.fetch(:api, 'http://ezid:4567')}/shoulder/#{@ezidconf.fetch(:sla_shoulder, 'ark:/99999/fk4')}"
    end

    def create_sla(params)
      ark = mint(mint_sla_url, params.fetch('name', ''))
      logger.info("SLA Ark Minted: #{ark}")
      add_sla(ark, params.fetch('name', ''), params.fetch('mnemonic', ''))
      ark
    end

    def mint_owner_url
      "#{@ezidconf.fetch(:api, 'http://ezid:4567')}/shoulder/#{@ezidconf.fetch(:owner_shoulder, 'ark:/99999/fk4')}"
    end

    def create_owner(params)
      ark = mint(mint_owner_url, params.fetch('name', ''))
      logger.info("Owner Ark Minted: #{ark}")
      add_owner(ark, params.fetch('name', ''), params.fetch('sla', ''))
      ark
    end

    def mint_collection_url
      "#{@ezidconf.fetch(:api, 'http://ezid:4567')}/shoulder/#{@ezidconf.fetch(:collection_shoulder, 'ark:/99999/fk4')}"
    end

    def mint_user_url
      "#{@ezidconf.fetch(:api, 'http://ezid:4567')}/shoulder/#{@ezidconf.fetch(:user_shoulder, 'ark:/99166/p9')}"
    end

    def do_mint(url, body)
      raise 'Minting not supported' unless @ezidconf.fetch(:supported, true)

      r = post_url_body(
        url,
        body: body.join("\n"),
        user: @ezidconf.fetch(:user, nil),
        password: @ezidconf.fetch(:password, nil)
      )
      m = /^([^:]*): (.*)$/.match(r)
      raise "Mint failure: #{r}" unless m
      raise "Mint failure: #{r}" unless m[1] == 'success'

      m[2]
    end

    def mint(url, description)
      # https://ezid.cdlib.org/doc/apidoc.html#internal-metadata
      body = []
      body << "_target: #{@ezidconf.fetch(:target, '')}"
      body << '_owner: merritt'
      body << '_profile: erc'
      body << '_status: reserved'
      body << '_export: no'
      body << "what: #{description}"

      do_mint(url, body)
    end

    def mint_user(url, dnid)
      # https://ezid.cdlib.org/doc/apidoc.html#internal-metadata
      body = []
      body << "_target: #{@ezidconf.fetch(:target, '')}"
      body << '_owner: merritt'
      body << '_profile: erc'
      body << '_status: reserved'
      body << '_export: no'
      body << "who: #{dnid}"
      body << 'what: Merritt User'
      body << "when: #{Date.today.strftime('%Y-%m-%d')}"

      do_mint(url, body)
    end

    def create_collection(params)
      ark = mint(mint_collection_url, params.fetch('description', ''))
      logger.info("Collection Ark Minted: #{ark}")
      add_collection(ark, params.fetch('description', ''), params.fetch('name', ''), public: params.key?('public'))
      # add ldap stuff
      ark
    end

    def add_collection(ark, name, mnemonic, public: false)
      vis = public ? 'public' : 'private'
      post_url_multipart(
        "#{inventory_host}/admin/collection/#{vis}",
        { adminid: ark, name: name, mnemonic: mnemonic }
      )
    end

    def add_owner(ark, name, sla_ark)
      post_url_multipart(
        "#{inventory_host}/admin/owner",
        { adminid: ark, name: name, slaid: sla_ark }
      )
    end

    def add_sla(ark, name, mnemonic)
      post_url_multipart(
        "#{inventory_host}/admin/sla",
        { adminid: ark, name: name, mnemonic: mnemonic }
      )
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

    def save_config(path, body, content_type: nil)
      arg = {
        body: body,
        bucket: @bucket,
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
      nil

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

    def get_config(path)
      arg = {
        bucket: @bucket,
        key: path
      }
      @s3_client.get_object(arg).body.read
    end

    def get_report(path)
      url, = @s3_presigner.presigned_request(
        :get_object,
        bucket: @report_bucket,
        key: path,
        expires_in: 604_800 # 7 days which is max allowed by AWS
      )
      url
    end

    def retrieve_report(path)
      @s3_client.get_object(
        bucket: @report_bucket,
        key: path
      ).body.read
    end

    def get_unit_test_results(path)
      table = AdminUI::FilterTable.new(
        columns: [
          AdminUI::Column.new(:Route, header: 'Route'),
          AdminUI::Column.new(:Result, header: 'Result'),
          AdminUI::Column.new(:Rows, header: 'Rows', cssclass: 'int'),
          AdminUI::Column.new(:Status, header: 'Status Code', cssclass: 'int'),
          AdminUI::Column.new(:Size, header: 'Size', cssclass: 'int'),
          AdminUI::Column.new(:Time, header: 'Time', cssclass: 'float'),
          AdminUI::Column.new(:Title, header: 'Title'),
          AdminUI::Column.new(:status, header: 'Status')
        ]
      )
      row = {}
      retrieve_report(path).each_line do |line|
        next unless line.start_with?('Result:')

        row = { status: 'PASS' }
        line.strip.split(';').each do |kv|
          k, v = kv.split(': ')
          k = k.strip.to_sym
          v = v.nil? ? '' : v.strip
          case k
          when :Rows, :Size, :Status
            v = v.to_i
          when :Time
            v = v.to_f
          end
          row[k] = v
        end
        row[:status] = 'FAIL' if row[:Result] == 'ERROR' || row.fetch(:Status, 0) >= 400
        table.add_row(AdminUI::Row.make_row(table.columns, row)) unless row.empty?
      end
      table.add_row(AdminUI::Row.make_row(table.columns, row)) unless row.empty?
      table
    end

    def get_doc_page(doc)
      key = "uc3/mrt/mrt-admin-sinatra/docs/#{UC3::UC3Client.stack_name}/#{doc}"
      @s3_client.get_object(
        bucket: @bucket,
        key: key
      ).body.read
    rescue StandardError
      ''
    end

    def get_report_url(path)
      table = AdminUI::FilterTable.new(
        columns: [
          AdminUI::Column.new(:url, header: 'URL')
        ]
      )
      table.add_row(AdminUI::Row.make_row(table.columns, { url: get_report(path) }))
      table
    end

    def list_reports(path, show_url: false)
      table = AdminUI::FilterTable.new(
        columns: [
          AdminUI::Column.new(:path, header: 'Report Path'),
          AdminUI::Column.new(:download, header: 'Download'),
          AdminUI::Column.new(:url, header: 'URL'),
          AdminUI::Column.new(:created, header: 'Created'),
          AdminUI::Column.new(:size, header: 'Size')
        ]
      )
      resp = @s3_client.list_objects_v2({
        bucket: @report_bucket,
        prefix: path
      })
      resp.contents.each do |s3obj|
        row = {
          path: s3obj.key,
          download: {
            href: "/ops/s3-reports/retrieve?report=#{URI.encode_www_form_component(s3obj.key)}",
            value: 'Download'
          },
          created: date_format(s3obj.last_modified, convert_timezone: true),
          size: s3obj.size
        }
        if path == 'unit-tests/'
          row[:download] = {
            href: "/ops/s3-reports/unit-test-results?report=#{URI.encode_www_form_component(s3obj.key)}",
            value: 'Review'
          }
        else
          row[:download] = {
            href: "/ops/s3-reports/retrieve?report=#{URI.encode_www_form_component(s3obj.key)}",
            value: 'Download'
          }
        end
        if show_url
          row[:url] = {
            href: "/saved-reports/url?report=#{URI.encode_www_form_component(s3obj.key)}",
            value: 'URL'
          }
        end
        table.add_row(AdminUI::Row.make_row(table.columns, row))
      end
      table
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

    def list_deleted_files(path: '')
      folderpath = URI.encode_www_form_component("/s3filesys/#{path}").gsub(%r{/$}, '')
      table = AdminUI::FilterTable.new(
        columns: [
          AdminUI::Column.new(:key, header: 'Filename'),
          AdminUI::Column.new(:version_id, header: 'Version ID'),
          AdminUI::Column.new(:modified, header: 'Last Modified'),
          AdminUI::Column.new(:actions, header: 'Actions')
        ],
        description: "[file system folder](/ops/show-folders/list?path=#{folderpath})"
      )
      unless path.empty?
        pre = File.dirname(path)
        row = {
          key: {
            href: "/ops/show-deleted-files/#{URI.encode_www_form_component(pre)}/",
            value: '..'
          }
        }
        table.add_row(AdminUI::Row.make_row(table.columns, row))
      end
      resp = @s3_client.list_object_versions({
        bucket: ENV.fetch('S3INGEST_BUCKET', ''),
        prefix: path,
        delimiter: '/'
      })
      resp.common_prefixes.each do |prefix|
        pre = prefix.prefix.gsub(%r{/$}, '')
        next if pre.empty?

        row = {
          key: {
            href: "/ops/show-deleted-files/#{URI.encode_www_form_component(pre)}/",
            value: File.basename(pre)
          }
        }
        table.add_row(AdminUI::Row.make_row(table.columns, row))
      end
      resp.delete_markers.each do |marker|
        next if marker.key.end_with?('/')

        row = {
          key: File.basename(marker.key),
          version_id: marker.version_id,
          modified: date_format(marker.last_modified, convert_timezone: true),
          actions: [
            {
              href: "/ops/restore-deleted-object-version?key=#{URI.encode_www_form_component(marker.key)}" \
                    "&version_id=#{marker.version_id}",
              value: 'Restore',
              cssclass: 'button',
              post: true
            }
          ]
        }
        table.add_row(AdminUI::Row.make_row(table.columns, row))
      end
      table
    end

    def restore_deleted_object_version(key, version_id)
      @s3_client.delete_object(
        bucket: ENV.fetch('S3INGEST_BUCKET', ''),
        key: key,
        version_id: version_id
      )
      { message: "Object version restored: #{key}" }
    rescue StandardError => e
      logger.error("Error restoring deleted object version: #{e}")
      { message: "Error restoring deleted object version: #{e}" }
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
