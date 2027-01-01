Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  # root "posts#index"
  resources :orders, only: %i[create] do
    member do
      post :pay
      post :cancel
    end
  end
  resources :events, only: %i[index create show update] do
    member do
      post :publish
      post :cancel
      get :sales_report
    end
  end
  post "signup", to: "signups#create"
  resource :session, only: %i[create destroy]
  get "me", to: "me#show"
  get "users/:user_id/orders", to: "orders#index"
  namespace :organizer do
    resources :events, only: :index
  end
end
