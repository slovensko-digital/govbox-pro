# frozen_string_literal: true

class MessageObjectPolicy < ApplicationPolicy
  attr_reader :user, :message_object

  def initialize(user, message_object)
    @user = user
    @message_object = message_object
  end

  class Scope < Scope
    def resolve
      scope.where(
        Message
          .select(1)
          .joins(message_threads_tags: { tag_groups: :group_memberships })
          .joins(:thread).where(message_threads: { box_id: @user.accessible_boxes.pluck(:id) })
          .where("message_objects.message_id = messages.id")
          .where(group_memberships: { user_id: @user.id })
          .arel.exists
      )
    end
  end

  def show?
    true
  end

  def update?
    @message_object.signable? && @message_object.message.signable_by?(@user)
  end

  def download?
    show?
  end

  def download_pdf?
    show?
  end

  def prepare_pdf?
    show?
  end

  def download_archived?
    show?
  end

  def signing_data?
    show?
  end

  def destroy?
    @message_object.message.destroyable?
  end
end
