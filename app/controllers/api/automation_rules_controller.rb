class Api::AutomationRulesController < Api::TenantController
  before_action :set_rule, only: %i[show destroy]

  def index
    @rules = @tenant.automation_rules.includes(:conditions, actions: :action_object).order(:id)
  end

  def show; end

  def create
    @rule = @tenant.automation_rules.new(rule_params)

    if @rule.save
      render :show, status: :created
    else
      render_unprocessable_content(@rule.errors.full_messages.join(', '))
    end
  end

  def destroy
    @rule.destroy!
    head :no_content
  end

  private

  def set_rule
    @rule = @tenant.automation_rules.find(params.expect(:id))
  end

  def rule_params
    permitted = params.expect(automation_rule: [:name, :trigger_event, { conditions: [%i[type attr value]], actions: [%i[type value tag webhook_id]] }])

    permitted.slice(:name, :trigger_event).merge(
      conditions_attributes: permitted.fetch(:conditions, []),
      actions_attributes: action_attributes(permitted.fetch(:actions, []))
    )
  end

  def action_attributes(actions)
    tags = tags_by_name(actions.pluck(:tag))

    actions.map do |action|
      action.except(:tag, :webhook_id).merge(action_object: action_object(action, tags))
    end
  end

  def tags_by_name(names)
    names.compact_blank.uniq.index_with { |name| @tenant.simple_tags.find_or_initialize_by(name: name) }
  end

  def action_object(action, tags)
    if action[:webhook_id].present?
      @tenant.automation_webhooks.find_by(id: action[:webhook_id])
    else
      tags[action[:tag]]
    end
  end
end
