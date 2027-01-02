Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  # root "posts#index"
  resources :orders, only: %i[index show create] do
    member do
      post :pay
      post :cancel
      post :refund
    end
  end
  resources :events, only: %i[index create show update] do
    member do
      post :publish
      post :cancel
      get :sales_report
      post "sales_report/summary", action: :sales_summary
    end
  end
  resources :ai_requests, only: :show
  resource :assistant, only: :create
  post "signup", to: "signups#create"
  resource :session, only: %i[create destroy]
  get "me", to: "me#show"
  namespace :organizer do
    resources :events, only: :index
  end
end
