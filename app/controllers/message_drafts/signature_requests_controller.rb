module MessageDrafts
  class SignatureRequestsController < ApplicationController
    before_action :set_message_draft, :set_message_objects

    def edit
      authorize MessageObjectsTag

      signers_scope = self.signers_scope.load
      @signers_changes = RelationChanges::Signers.new(
        signers_scope: signers_scope,
        assignments: RelationChanges::Signers.build_signature_requested_assignments(
          message_objects: @message_objects,
          signers_scope: signers_scope
        )
      )
    end

    def prepare
      authorize MessageObjectsTag

      @signers_changes = RelationChanges::Signers.new(
        signers_scope: signers_scope,
        assignments: signers_assignments
      )
    end

    def update
      authorize MessageObjectsTag

      signers_changes = RelationChanges::Signers.new(
        signers_scope: signers_scope.includes(tenant: :signature_requested_tag),
        assignments: signers_assignments
      )

      signers_changes.save(@message_objects)

      # status: 303 is needed otherwise PATCH is kept in the following redirect https://apidock.com/rails/ActionController/Redirecting/redirect_to
      redirect_to message_thread_path(@message_draft.thread, anchor: helpers.dom_id(@message_draft)),
                  notice: "Podpisové štítky boli upravené",
                  status: 303
    end

    private

    def set_message_draft
      @message_draft = policy_scope(MessageDraft).find(params[:message_draft_id])
    end

    def signers_scope
      tenant = Current.tenant
      # already requested signers are kept so that their requests can be removed
      assigned_tags = MessageObjectsTag.where(message_object: @message_objects)
      requests = tenant.signature_requested_from_tags.where(id: assigned_tags.select(:tag_id))

      personal_recipients = tenant.users.where(id: requests.select(:owner_id))
      personal_memberships = GroupMembership.where(user: personal_recipients, group: UserGroup.all)
      # User#user_group takes the first personal group in primary key order.
      personal_groups = UserGroup.where(id: personal_memberships.group(:user_id).select("MIN(group_id)"))
      group_requests = requests.where(owner_id: nil)
      signer_group = SignerGroup.where(tenant_id: group_requests.select(:tenant_id)).limit(1)

      requested = tenant.groups.where(id: personal_groups).or(tenant.groups.where(id: signer_group))
      eligible = tenant.groups.where(id: @message_draft.signer_groups.map(&:id))

      eligible.or(requested).order(:name)
    end

    def set_message_objects
      ids = params[:object_ids] || []

      @message_objects = @message_draft.objects.where(id: ids)
    end

    def signers_assignments
      params.require(:assignments).permit(init: {}, new: {})
    end
  end
end
