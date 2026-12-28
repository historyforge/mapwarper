# Schema loads skip the role inserts from the original migrations.
['super user', 'editor', 'administrator', 'developer', 'trusted'].each do |name|
  Role.find_or_create_by!(name: name)
end
