xml.instruct! :xml, version: '1.0'
xml.rss version: '2.0' do
  xml.channel do
    xml.title @title
    xml.description t('.feed_description')
    xml.link url_for(format: :html, only_path: false)
    @audits.each do |audit|
      typename = { 'Map' => 'Map', 'Gcp' => 'Control Point' }.fetch(audit.auditable_type)
      actor = audit.user ? audit.user.login.capitalize : '--'
      link = activity_details_url(id: audit)
      xml.item do
        xml.title "#{typename} #{audit.auditable_id} #{t('.changed')} by #{actor}"
        xml.description "#{t('.action')}: #{audit.action.gsub(/\W/, '')}\n#{summary(audit)}\n #{t('audits.show.version')}: #{audit.version}"
        xml.pubDate audit.created_at.rfc2822
        xml.link link
        xml.guid link
      end
    end
  end
end
