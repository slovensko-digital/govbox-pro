# frozen_string_literal: true

module PdfVisualizationOperations
  extend ActiveSupport::Concern

  UPVS_FORM_IDENTIFIER_PATTERN = /([^\/]+)\/(\d+\.\d+)\z/

  included do
    has_one :pdf_visualization, as: :owner, dependent: :destroy

    def prepare_pdf!
      return pdf_visualization if pdf_visualization&.settled?

      visualization = pdf_visualization || build_pdf_visualization
      return visualization unless start_preparing(visualization)

      GeneratePdfVisualizationJob.perform_later(visualization)
      visualization
    rescue ActiveRecord::RecordNotUnique
      reload_pdf_visualization # someone else has just started preparing it
    end

    # Of two clicks on a PDF that failed, only the first one starts preparing it again.
    def start_preparing(visualization)
      return visualization.update!(status: :pending, content: nil, content_digest: content_digest) if visualization.new_record?

      visualization.with_lock do
        next false if visualization.settled?

        visualization.update!(status: :pending, content: nil, content_digest: content_digest)
      end
    end

    def content_digest
      digested = content.to_s
      return @content_digest if @digested_content.equal?(digested)

      @digested_content = digested
      @content_digest = Digest::SHA256.hexdigest(digested)
    end

    # The PDF the FS API made for the current content and GO keeps
    def prepared_pdf_visualization
      prepared = fs_pdf_source&.pdf_visualization
      prepared.content if prepared&.downloadable?
    end

    def prepare_pdf_visualization(in_background: false)
      prepared = prepared_pdf_visualization
      return prepared if prepared

      pdf = prepare_pdf_visualization_from_template || prepare_pdf_visualization_from_form(in_background: in_background)
      return pdf if pdf || fs_pdf_visualization_supported?

      prepare_pdf_visualization_from_html
    end

    def prepare_pdf_visualization_from_form(in_background: false)
      return unless form? && xml_content?

      message.form.try(:pdf_visualization, self, in_background: in_background)
    end

    # The object the FS API makes the PDF of: for a signed form, the form inside it.
    def fs_pdf_source
      return @fs_pdf_source if defined?(@fs_pdf_source)

      @fs_pdf_source = if fs_pdf_visualization_enabled?
        try(:nested_message_objects)&.find(&:fs_pdf_visualization_supported?) || (self if fs_pdf_visualization_supported?)
      end
    end

    def fs_pdf_visualization_supported?
      return @fs_pdf_visualization_supported if defined?(@fs_pdf_visualization_supported)

      @fs_pdf_visualization_supported = fs_pdf_visualization_enabled? && xml_content?
    end

    # The cheap checks, a thread page asks them for each of its messages
    def fs_pdf_visualization_enabled?
      form? && message.tenant.feature_enabled?(:fs_pdf_visualization) && message.form.try(:pdf_visualization_supported?, self)
    end

    def reload(*)
      remove_instance_variable(:@fs_pdf_source) if defined?(@fs_pdf_source)
      remove_instance_variable(:@fs_pdf_visualization_supported) if defined?(@fs_pdf_visualization_supported)
      super
    end

    def xml_content?
      xml? || (is_signed? && unsigned_content.present?)
    end

    def prepare_pdf_visualization_from_template
      return unless form&.xsl_fo
      return unless unsigned_content
      return unless xml?

      begin
        xml_file = Tempfile.new("#{id}.xml")
        xml_file.write(xml_unsigned_content)
        xml_file.rewind

        xsl_file = Tempfile.new("#{id}.fo.xsl")
        xsl_file.write(form.xsl_fo.to_s)
        xsl_file.rewind

        pdf_file = Tempfile.new("#{id}.pdf")

        success = system "fop -xml #{xml_file.path} -c #{Rails.root + 'config/apache_fop/fop.xconf'} -xsl #{xsl_file.path} -pdf #{pdf_file.path}"

        if success
          pdf_file.rewind
          pdf_file.read
        end
      ensure
        xml_file.close
        xsl_file.close
        pdf_file.close

        xml_file.unlink
        xsl_file.unlink
        pdf_file.unlink
      end
    end

    def prepare_pdf_visualization_from_html
      return unless form?
      return unless message.html_visualization.present?

      Grover.new(
        full_html_document_from_body_content(MessageHelper.html_visualization_for_display(message)),
        format: 'A4',
        margin: {
          top: '15px',
          bottom: '15px',
          left: '15px',
          right: '15px'
        },
        display_url: ENV['PDF_DISPLAY_URL']
      ).to_pdf
    end

    def xml_unsigned_content
      document = Nokogiri::XML(unsigned_content) do |config|
        config.noblanks.huge
      end
      document = Nokogiri::XML(document.xpath('*:XMLDataContainer/*:XMLData/*').to_xml) do |config|
        config.noblanks.huge
      end if document.xpath('*:XMLDataContainer/*:XMLData').any?

      document
    end

    def form
      return unless xml?
      return if message.metadata.dig("fs_message_type").present?

      xml_document = xml_unsigned_content
      # TODO forms without posp_id, posp_versions
      posp_id, posp_version = xml_document&.root&.namespace&.href&.match(UPVS_FORM_IDENTIFIER_PATTERN)&.captures

      ::Upvs::Form.find_by(
        identifier: posp_id,
        version: posp_version
      ) if posp_id && posp_version
    end

    def find_or_create_form
      return unless xml?

      xml_document = xml_unsigned_content
      posp_id, posp_version = xml_document&.root&.namespace&.href&.match(UPVS_FORM_IDENTIFIER_PATTERN)&.captures

      ::Upvs::Form.find_or_create_by(
        identifier: posp_id,
        version: posp_version
      ) if posp_id && posp_version
    end

    def downloadable_as_pdf?
      return true if xml? && form&.xsl_fo&.present?
      return true if fs_pdf_visualization_supported?
      # Not html_visualization.present?: the export preview loads messages without their large visualizations.
      return true if form? && message.html_visualization_present?
      false
    end

    def xml?
      if is_signed?
        nested_message_objects&.where("mimetype ILIKE ANY ( array[?] )", Utils::XML_MIMETYPES.map {|val| "#{val}%" })&.any?
      else
        Utils::XML_MIMETYPES.any? { |xml_mimetype| xml_mimetype == Utils.mimetype_without_optional_params(mimetype) }
      end
    end

    def full_html_document_from_body_content(body_content)
      <<-HTML
      <html>
        <head>
          <meta http-equiv="content-type" content="text/html; charset=utf-8" />
        </head>
        <body>
          #{body_content}
        </body>
      </html>
      HTML
    end
  end
end
