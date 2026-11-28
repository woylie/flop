defmodule MyApp.BinaryIdArray do
  @moduledoc false
  use Ecto.Schema
  use Flop.Schema

  @flop_options [filterable: [:ids], sortable: []]

  schema "binary_id_arrays" do
    field :ids, {:array, :binary_id}
  end
end
