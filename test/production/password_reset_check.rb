# Render only. Never generate a real reset token or deliver a message.
abort 'Expected HFMaps' unless Rails.env.production? && ENV.fetch('BASE_URL') == 'maps.historyforge.net'

user = User.new(email: 'preview@example.test')
message = Devise::Mailer.reset_password_instructions(user, 'preview-token').message
address = ['historyforge@thehistorycenter.net']
abort 'Incorrect sender' unless message.from == address
abort 'Incorrect reply address' unless message.reply_to == address
link = Nokogiri::HTML(message.body.decoded).at_css('a')['href']
abort 'Incorrect reset link' unless link == 'https://maps.historyforge.net/u/password/edit?reset_password_token=preview-token'

puts 'Verified HFMaps reset sender, reply address and HTTPS link'
