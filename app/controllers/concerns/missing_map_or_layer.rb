module MissingMapOrLayer
  extend ActiveSupport::Concern

  included do
    rescue_from ActiveRecord::RecordNotFound, with: :missing_map_or_layer
  end

  private

  def missing_map_or_layer
    # WMS FORMAT describes the image, and XYZ tiles allow an omitted extension.
    return head :not_found if %w[wms tile].include?(action_name)

    respond_to do |format|
      format.html do
        flash[:notice] = t("#{controller_name}.show.not_found")
        redirect_to action: :index
      end
      format.json { render json: { stat: 'not found', items: [] }, status: :not_found }
      format.any { head :not_found }
    end
  end
end
