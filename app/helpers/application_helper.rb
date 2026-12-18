module ApplicationHelper
  def nice_datetime(datetime)
    if datetime.today?
      l(datetime, format: '%H:%M')
    elsif datetime.year == Date.current.year
      l(datetime, format: '%e. %b')
    else
      l(datetime, format: '%e. %b %Y')
    end
  end

  def nice_datetime_with_time(datetime, full_date: false)
    if datetime.today? && !full_date
      l(datetime, format: '%H:%M')
    elsif datetime.year == Date.current.year && !full_date
      l(datetime, format: '%e. %b %H:%M')
    else
      l(datetime, format: '%e. %b %Y %H:%M')
    end
  end

  def to_icon_name(thing)
    case thing
    when Notifications::NewMessageThread
      "envelope"
    when Notifications::NewMessage
      "chat-bubble-left-right"
    when Notifications::MessageThreadNoteChanged
      "pencil-square"
    when Notifications::ExportStarted
      "folder"
    when Notifications::ExportFinished
      "folder-arrow-down"
    when Notifications::ExportFailed
      "exclamation-triangle"
    end
  end

  # Spinner + text for data-turbo-submits-with; a plain String, so ERB escapes it inside the attribute.
  def submitting_label(text)
    spinner = tag.svg(class: "animate-spin -ml-0.5 h-4 w-4", viewBox: "0 0 24 24", fill: "none", aria: { hidden: true }) do
      tag.circle(class: "opacity-25", cx: 12, cy: 12, r: 10, stroke: "currentColor", "stroke-width": 4) +
        tag.path(class: "opacity-75", fill: "currentColor", d: "M4 12a8 8 0 0 1 8-8V0C5.373 0 0 5.373 0 12h4z")
    end
    String.new(safe_join([spinner, text]))
  end

  def sort_tags(tags)
    tags.sort_by(&:name).sort_by { |i| i.type.in?(%w[ValidationWarningTag ValidationErrorTag ProblemTag SubmissionErrorTag UnprocessableTag]) ? 1 : 0 }
  end
end
