module MessageQueryHelper
  # SQL statements run by the block that read messages together with their HTML visualization.
  # FS visualizations take hundreds of kilobytes per message, so loading them for a whole export
  # exhausts the memory of the process.
  def queries_loading_html_visualization(&)
    statements = []
    collect = ->(*, payload) { statements << payload[:sql] }
    ActiveSupport::Notifications.subscribed(collect, "sql.active_record", &)

    statements.select do |sql|
      columns = sql[/\ASELECT (.+?) FROM "messages"/m, 1]
      next false unless columns

      # A regular expression test on the visualization returns a boolean, not the content.
      columns.split(/,\s*/).reject { |item| item.include?(" ~ ") }.any? do |item|
        item == '"messages".*' || item.include?("html_visualization")
      end
    end
  end
end
