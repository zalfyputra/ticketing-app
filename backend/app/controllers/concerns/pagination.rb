module Pagination
  PER_PAGE = 20
  PAGES = 1..10_000

  private
    # Returns the requested page of the scope and the matching "meta" object.
    def paginate(scope)
      page = params[:page].to_s.to_i.clamp(PAGES)
      records = scope.limit(PER_PAGE).offset((page - 1) * PER_PAGE)

      [ records, { page: page, per_page: PER_PAGE, total: scope.count } ]
    end
end
