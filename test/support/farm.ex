defmodule MyApp.Farm do
  @moduledoc """
  Defines an Ecto schema for testing.
  """
  use Ecto.Schema

  schema "farms" do
    field :name, :string
    field :acreage, :integer
    field :tags, {:array, :string}
    field :attributes, :map
    field :extra, {:map, :string}
  end
end
