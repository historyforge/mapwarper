class Api::V1::DocumentationController < ApplicationController
  def index
    renderer = Redcarpet::Render::HTML.new(hard_wrap: true, with_toc_data: true)
    markdown = Redcarpet::Markdown.new(renderer, fenced_code_blocks: true, autolink: true, tables: true)
    guide = Rails.root.join('README_API.md').read
    render html: markdown.render(guide).html_safe, layout: 'markdown'
  end
end
