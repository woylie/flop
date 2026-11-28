defmodule MyApp.Fruit do
  @moduledoc """
  Defines an Ecto schema for testing.
  """
  use Ecto.Schema
  use Flop.Schema

  import Ecto.Query

  alias MyApp.Farm

  @flop_options [
    filterable: [
      :id,
      :name,
      :family,
      :variety,
      :seed_count,
      :ripeness,
      :tags,
      :harvested_on,
      :picked_at,
      :delivery_time,
      :organic,
      :weight,
      :batch_id,
      :attributes,
      :extra,
      :farm_acreage,
      :farm_name,
      :farm_tags,
      :farm_attributes,
      :farm_extra,
      :full_name,
      :name_and_farm_name,
      :reverse_name,
      :dynamic_seed_count,
      :dynamic_farm_name
    ],
    sortable: [
      :id,
      :name,
      :family,
      :variety,
      :seed_count,
      :ripeness,
      :harvested_on,
      :picked_at,
      :delivery_time,
      :organic,
      :weight,
      :batch_id,
      :farm_acreage,
      :farm_name,
      :dynamic_seed_count,
      :dynamic_farm_name
    ],
    adapter_opts: [
      compound_fields: [
        full_name: [:name, :variety],
        name_and_farm_name: [:name, :farm_name]
      ],
      join_fields: [
        farm_acreage: [
          binding: :farm,
          field: :acreage,
          path: [:farm, :acreage],
          ecto_type: :integer
        ],
        farm_name: [
          binding: :farm,
          field: :name,
          path: [:farm, :name],
          ecto_type: :string
        ],
        farm_tags: [
          binding: :farm,
          field: :tags,
          path: [:farm, :tags],
          ecto_type: {:array, :string}
        ],
        farm_attributes: [
          binding: :farm,
          field: :attributes,
          path: [:farm, :attributes],
          ecto_type: {:map, :string}
        ],
        farm_extra: [
          binding: :farm,
          field: :extra,
          path: [:farm, :extra],
          ecto_type: :map
        ]
      ],
      custom_fields: [
        reverse_name: [
          filter: {__MODULE__, :reverse_name_filter, []},
          ecto_type: :string
        ],
        dynamic_seed_count: [
          field_dynamic: {__MODULE__, :seed_count_dynamic, []},
          ecto_type: :integer,
          path: [:seed_count]
        ],
        dynamic_farm_name: [
          field_dynamic: {__MODULE__, :farm_name_dynamic, []},
          bindings: [:farm],
          ecto_type: :string,
          path: [:farm, :name]
        ]
      ]
    ],
    default_limit: 60,
    default_order: %{
      order_by: [:name],
      order_directions: [:asc]
    },
    pagination_types: [:first, :last, :offset]
  ]

  @primary_key {:id, :binary_id, autogenerate: true}
  schema "fruits" do
    field :name, :string
    field :family, :string
    field :variety, :string
    field :seed_count, :integer
    field :ripeness, Ecto.Enum, values: [:unripe, :ripe, :overripe]
    field :tags, {:array, :string}
    field :harvested_on, :date
    field :picked_at, :naive_datetime
    field :delivery_time, :time
    field :organic, :boolean
    field :weight, :decimal
    field :batch_id, Ecto.UUID
    field :attributes, :map
    field :extra, {:map, :string}

    belongs_to :farm, Farm
  end

  def reverse_name_filter(query, %Flop.Filter{value: value}, _) do
    reversed = value
    where(query, [f], f.name == ^reversed)
  end

  def seed_count_dynamic(_opts) do
    dynamic([f], f.seed_count)
  end

  def farm_name_dynamic(_opts) do
    dynamic([farm: farm], farm.name)
  end
end
