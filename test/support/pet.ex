defmodule MyApp.Pet do
  @moduledoc """
  Defines an Ecto schema for testing.
  """
  use Ecto.Schema
  use Flop.Schema
  import Ecto.Query

  alias MyApp.Owner

  @flop_options [
    filterable: [],
    sortable: [:name, :age],
    max_limit: 1000,
    adapter_opts: [
      compound_fields: [
        full_name: [:family_name, :given_name],
        pet_and_owner_name: [:name, :owner_name]
      ],
      join_fields: [
        owner_age: [
          binding: :owner,
          field: :age,
          ecto_type: :integer
        ],
        owner_name: [
          binding: :owner,
          field: :name,
          path: [:owner, :name],
          ecto_type: :string
        ]
      ],
      custom_fields: [
        reverse_name: [
          filter: {__MODULE__, :reverse_name_filter, []},
          ecto_type: :string
        ]
      ]
    ]
  ]

  @primary_key {:id, :id, autogenerate: true}
  schema "pets" do
    field :age, :integer
    field :family_name, :string
    field :given_name, :string
    field :name, :string
    field :species, :string
    field :mood, Ecto.Enum, values: [:happy, :relaxed, :playful]
    field :tags, {:array, :string}, default: []

    belongs_to :owner, Owner
  end

  def reverse_name_filter(query, %Flop.Filter{value: value}, _) do
    reversed = value
    where(query, [p], p.name == ^reversed)
  end
end
