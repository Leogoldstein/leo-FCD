function build_rasterplot_peaks(varargin)
% Compatibility entry point for the unified raster figure builder.
    build_rasterplot_individual(varargin{:});
    build_rasterplot_summary(varargin{:});
    build_rasterplot_all_dates_all_ages(varargin{:});
end
