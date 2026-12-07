# frozen_string_literal: true

require 'redcarpet'

# admin ui components
module AdminUI
  MENU_ROOT = '/'
  MENU_HOME = '/home'
  MENU_SOURCE = '/source'
  MENU_RESOURCES = '/resources'
  MENU_QUERY = '/queries'

  ## Menu (array of submenus and menu items)
  class Menu
    def initialize(path, title, parent: nil, classes: '')
      @path = path
      @title = title
      @parent = parent
      @depth = parent.nil? ? 1 : parent.depth + 1
      @top = parent.nil? ? self : parent.top
      @top.paths[path] = self
      @children = []
      @classes = classes
    end

    attr_accessor :title, :parent, :top, :children, :path, :depth, :classes

    def full_path
      paths = []
      current = self
      paths << path
      while current.parent
        current = current.parent
        paths << current.path
      end
      paths.reverse.join('/')
    end

    def add_submenu(path, title, item, classes)
      child = Menu.new(path, title, parent: self, classes: classes)

      route = item.fetch(:route, '')
      description = item.fetch(:description, '')
      breadcrumb = item.fetch(:breadcrumb, false)

      if breadcrumb && !route.empty?
        child.top.route_names[route] =
          { title: title, description: description, breadcrumb: true, route: route }
      end
      @children << child
      child
    end

    def add_menu_item(route, title, item, classes: '')
      mi = MenuItem.new(self, route, title, item, classes: classes)
      @children << mi
      mi
    end

    def render
      s = %(
      <li role="none" class="#{classes}">
        <a aria-haspopup="true" aria-expanded="false" href="#" role="menuitem" title="#{title}">#{title}</a>
        <ul class="submenu" role="menu" aria-label="#{title} submenu">
      )
      children.each do |item|
        s += item.render
      end
      s += %(
      </ul>
      </li>
      )
      s
    end
  end

  ## Top menu bar
  # contains a hash of menu paths to menus
  # contains a hash of normalized routes to page names and descriptions
  class TopMenu < Menu
    def self.instance
      @instance ||= TopMenu.new
      @instance
    end

    def create_menu_item_for_path(path, item, classes)
      route = item.fetch(:route, '')
      menu = route.empty? || !item.fetch(:items, []).empty?

      title = item.fetch(:title, '')

      parpath = path
      if @paths.key?(parpath)
        if menu
          @paths[parpath].add_submenu(path, title, item, classes)
        else
          @paths[parpath].add_menu_item(route, title, item)
        end
      else
        parpath = File.dirname(path) until @paths.key?(parpath)
        if menu
          @paths[parpath].add_submenu(path, title, item, classes)
        else
          @paths[parpath].add_submenu(path, path, item, classes)
          create_menu_item_for_path(path, item, classes)
        end
      end
    end

    def initialize
      @paths = {}
      @route_names = {}
      @skip_paths = []
      super('/', '', parent: nil)
    end

    attr_accessor :paths, :route_names, :skip_paths

    def breadcrumbs_for_route(route)
      breadcrumbs = []
      while route != '/'
        route = File.dirname(route)
        breadcrumbs << { title: @route_names[route][:title], url: route } if @route_names.key?(route)
      end
      breadcrumbs.reverse
    end

    def description_for_route(route)
      desc = ''
      if @route_names.key?(route)

        desc = @route_names[route].fetch(:description, '')
        if @route_names[route].fetch(:breadcrumb, false) && desc.empty?
          @route_names.each do |key, value|
            next unless File.dirname(key) == route

            desc += if %w[post delete].include?(value[:method])
                      "\n- #{value[:title]} ⚙️"
                    else
                      "\n- [#{value[:title]}](#{value[:route]})"
                    end
          end
        end
      end
      desc
    end

    def render
      s = %(
      <nav>
      <ul class="menu" role="menubar">
      )
      children.each do |item|
        s += item.render
      end
      s += %(
      <li class="search">
        <span class="search">
        <form action="/search" method="post" class="search">
        <label for="search">Search: </label>
        <select id="search_type" class="search" name="search_type">
          <option value="ark">Ark</option>
          <option value="inv_object_id">inv_object_id</option>
          <option value="localid">Local Id</option>
          <option value="erc_what">erc_what</option>
          <option value="erc_who">erc_who</option>
          <option value="erc_when">erc_when</option>
          <option value="filename">filename</option>
          <option value="container">container</option>
          <option value="arklist">Ark List</option>
          <option value="locidlist">Local ID List</option>
        </select>
        <input id="search"class="search" name="search" type="text" width="25" value=""/>
        <input type="submit" value="Go" />
        </form>
        </span>
      </li>
      </ul>
      </nav>
      )
      s
    end
  end

  ## Menu item (hash of title, description and full route (path and query string)
  class MenuItem
    def initialize(parent, route, title, item, classes: '')
      @parent = parent
      @title = title
      @route = route
      @confmsg = item.fetch(:confmsg, title)
      @classes = classes
      @description = item.fetch(:description, '')
      @tbd = item.fetch(:tbd, false)
      @external = item.fetch(:external, false)
      @method = item.fetch(:method, 'get')
      @breadcrumb = item.fetch(:breadcrumb, false)

      @parent.top.route_names[route_normalized] =
        { title: title, description: description, route: @route, method: @method }
    end

    attr_accessor :title, :route, :description, :tbd, :breadcrumb, :external, :method, :confmsg, :classes

    def route_normalized
      arr = @route.split('?')
      return @route if arr.length == 1

      arr[1] = arr[1].gsub('/', '_')
      arr.join('?')
    end

    def render
      return '' if @breadcrumb

      carr = @classes.split
      carr << 'tbd' if @tbd
      lclass = carr.join(' ')
      if @method == 'get'
        icon = @external ? ' 🔗' : ''
        target = @external ? '_blank' : '_self'
        %(
          <li role="none">
            <a role="menuitem"
              class="#{lclass}"
              href="#{route}"
              title="#{title}"
              target="#{target}"
            >
            <span>#{title}#{icon}</span>
            </a>
          </li>
        )
      else
        icon = ' ⚙️'
        %(
          <li role="none">
            <a role="none"
              class="post-link"
              data-route="#{route}"
              confmsg="#{confmsg}"
              title="#{title}"
            >
            <span>#{title}#{icon}</span>
            </a>
          </li>
        )
      end
    end
  end

  # Web context for the UI
  class Context
    @css = 'empty.css'
    @index_md = 'app/markdown/uc3/index.md'
    class << self
      attr_accessor :css, :index_md
    end

    def initialize(route, params, title: nil, auxtitle: '', show_formats: true)
      @route = route
      @params = params
      page = TopMenu.instance.route_names[route]
      deftitle = title || File.basename(route).capitalize
      @title = page ? page.fetch(:title, deftitle) : deftitle
      @auxtitle = auxtitle
      @description = TopMenu.instance.description_for_route(@route)
      @breadcrumbs = breadcrumbs
      # Breadcrumbs are an array of hashes with keys :title and :url
      @show_formats = show_formats

      @ctime = if File.exist?('/var/tast/Gemfile.lock')
                 File.ctime('/var/task/Gemfile.lock').strftime('%Y%m%d_%H%M%S')
               else
                 Time.now.strftime('%Y%m%d_%H%M%S')
               end
    end

    def classes
      classes = []
      begin
        classes << 'no-db' unless UC3Query::QueryClient.client.enabled
        classes << 'no-zk' unless UC3Queue::ZKClient.client.enabled || UC3::UC3Client.dbsnapshot_stack?
        classes << 'no-ldap' unless UC3Ldap::LDAPClient.client.enabled
      rescue StandardError
        # allow clients to be commented out for debugging
      end
      classes
    end

    def breadcrumbs
      TopMenu.instance.breadcrumbs_for_route(@route)
    end

    def description
      description = Redcarpet::Markdown.new(
        Redcarpet::Render::HTML.new,
        fenced_code_blocks: true,
        tables: true,
        autolink: true
      ).render(@description)
      Mustache.render(description, ENV)
    end

    def altformats
      return unless @show_formats

      %(
          <a href="#{UC3::UC3Client.make_url_with_key(@route, @params, 'admintoolformat', 'json')}">JSON</a>
          <a href="#{UC3::UC3Client.make_url_with_key(@route, @params, 'admintoolformat', 'csv')}">CSV</a>
          <a href="#{UC3::UC3Client.make_url_with_key(@route, @params, 'admintoolformat', 'text')}">TEXT</a>
        )
    end

    def to_h
      {
        title: @title,
        route: @route,
        description: @description
      }
    end

    attr_accessor :title, :route, :ctime, :auxtitle
  end
end
