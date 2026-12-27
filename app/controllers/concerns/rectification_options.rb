module RectificationOptions
  TRANSFORMS = { 'auto' => '', 'p1' => '-order 1', 'p2' => '-order 2', 'p3' => '-order 3', 'tps' => '-tps' }.freeze
  RESAMPLING = { 'near' => '-rn', 'bilinear' => '-rb', 'cubic' => '-rc', 'cubicspline' => '-rcs' }.freeze

  private

  def warp_map
    @map.warp!(RESAMPLING.fetch(params[:resample_options], '-rn'),
               TRANSFORMS.fetch(params[:transform_options], ''), params[:use_mask])
  end
end
