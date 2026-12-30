# == Schema Information
#
# Table name: tags
#
#  id               :bigint           not null, primary key
#  color            :enum
#  external_name    :string
#  icon             :string
#  name             :string           not null
#  tag_groups_count :integer          default(0), not null
#  type             :string           not null
#  visible          :boolean          default(TRUE), not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  owner_id         :bigint
#  tenant_id        :bigint           not null
#
class AuthorTag < Tag
  before_destroy :delete_from_messages_and_threads, prepend: true

  def destroyable?
    false
  end

  private

  def delete_from_messages_and_threads
    messages_tags.delete_all
    message_threads_tags.delete_all
  end
end
