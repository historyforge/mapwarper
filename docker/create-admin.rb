# Run interactively with docker compose exec web bundle exec rails runner docker/create-admin.rb
require 'io/console'

print 'Login: '
login = STDIN.readline.strip
print 'Email: '
email = STDIN.readline.strip
password = STDIN.getpass('Password: ')
confirmation = STDIN.getpass('Confirm password: ')

User.transaction do
  user = User.new(login: login, email: email, password: password, password_confirmation: confirmation)
  user.skip_confirmation!
  user.save!
  ['super user', 'administrator'].each do |name|
    user.roles << Role.find_by!(name: name)
  end
end
puts "Created administrator #{login}."
