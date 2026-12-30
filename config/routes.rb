Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  # root "posts#index"
  resources :orders, only: %i[create]
  resources :events, only: %i[create show update]
  post "signup", to: "signups#create"
  resource :session, only: %i[create destroy]
  get "me", to: "me#show"
  get "events/:event_id/sales_report", to: "events#sales_report"
  post "events/:id/publish", to: "events#publish"
  post "events/:id/cancel", to: "events#cancel"
  get "users/:user_id/orders", to: "orders#index"
  namespace :organizer do
    resources :events, only: :index
  end
end
