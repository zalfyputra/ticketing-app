Rails.application.routes.draw do
  # The UI, and the document from swagger/ that it loads
  mount Rswag::Ui::Engine => "/api-docs"
  mount Rswag::Api::Engine => "/api-docs"

  namespace :api, defaults: { format: :json } do
    namespace :v1 do
      resources :registrations, only: :create
      resource :session, only: %i[create destroy]
      resources :events, only: %i[index show] do
        resources :orders, only: :create
      end
      resources :orders, only: %i[index show] do
        post :cancel, on: :member
      end
      namespace :organizer do
        resources :events, only: %i[index show create update] do
          member do
            post :publish
            get :sales, to: "sales#show"
          end
          resources :ticket_categories, only: %i[create update]
        end
      end
      namespace :webhooks do
        post :midtrans, to: "midtrans#create"
      end
    end
  end

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  root to: redirect("/api-docs", status: 302)

  # Keep this last: it answers every path and method that no route above matches.
  match "(*path)", to: "errors#not_found", via: :all, defaults: { format: :json }
end
