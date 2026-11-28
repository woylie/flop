defmodule Flop.Generators do
  @moduledoc false
  use ExUnitProperties

  alias MyApp.Farm
  alias MyApp.Fruit

  @dialyzer {:nowarn_function, [pagination_parameters: 1]}

  @order_directions [
    :asc,
    :asc_nulls_first,
    :asc_nulls_last,
    :desc,
    :desc_nulls_first,
    :desc_nulls_last
  ]

  @whitespace ["\u0020", "\u2000", "\u3000"]

  def filterable_field(schema, kinds, type_groups) do
    schema
    |> Flop.schema_option(:filterable)
    |> Enum.filter(fn field ->
      %Flop.FieldInfo{ecto_type: ecto_type} =
        field_info = Flop.Schema.field_info(schema, field)

      kind(field_info) in kinds and type_group(ecto_type) in type_groups
    end)
    |> member_of()
  end

  @scalar_types [
    :boolean,
    :date,
    :decimal,
    :integer,
    :naive_datetime,
    :string,
    :time
  ]

  defp kind(%Flop.FieldInfo{extra: %{type: :custom, field_dynamic: {_, _, _}}}),
    do: :field_dynamic

  defp kind(%Flop.FieldInfo{extra: %{type: type}}), do: type

  defp type_group({:array, :string}), do: :array
  defp type_group({:map, _}), do: :map
  defp type_group({:parameterized, {Ecto.Enum, _}}), do: :enum
  defp type_group(Ecto.UUID), do: :uuid
  defp type_group(type) when type in [:map | @scalar_types], do: type
  defp type_group(_), do: :other

  @words ~w(al ali alma bo bob bobby cy cyra)
  @tags ~w(cat dog fox)

  @values %{
    boolean: {[true, false], []},
    date: {[~D[2026-01-01], ~D[2026-01-02], ~D[2026-02-01]], [~D[2025-12-31]]},
    decimal:
      {Enum.map(~w(0.25 1.75 2.25 3.75), &Decimal.new/1),
       Enum.map(~w(0.05 9.95), &Decimal.new/1)},
    integer: {Enum.to_list(1..10), [0, 11]},
    naive_datetime:
      {[
         ~N[2026-01-01 08:00:00],
         ~N[2026-01-01 20:30:00],
         ~N[2026-01-02 08:00:00]
       ], [~N[2025-12-31 23:59:59]]},
    string: {@words, ~w(aa zed)},
    time: {[~T[08:00:00], ~T[12:30:00], ~T[20:15:00]], [~T[00:00:00]]},
    uuid:
      {~w(0b4e3f6a-1c2d-4e5f-8a9b-0c1d2e3f4a5b 5f6e7d8c-9b0a-4c1d-8e2f-3a4b5c6d7e8f),
       ~w(ffffffff-ffff-4fff-bfff-ffffffffffff)}
  }

  def list_of_fruits(opts) do
    opts = Keyword.validate!(opts, [:length, null_arrays: true])
    null_arrays? = opts[:null_arrays]
    farm = row(Farm, %{}, null_arrays?)
    farm = if null_arrays?, do: maybe_nil(farm), else: farm
    overrides = %{farm: farm}

    gen all count <- integer(opts[:length]),
            fruits <-
              list_of(row(Fruit, overrides, null_arrays?), length: count) do
      fruits
    end
  end

  defp row(schema, overrides, null_arrays?) do
    keys = schema.__schema__(:primary_key) ++ foreign_keys(schema)

    (schema.__schema__(:fields) -- keys)
    |> Map.new(fn field ->
      type = schema.__schema__(:type, field)
      {field, column_value(type, schema, field, null_arrays?)}
    end)
    |> Map.merge(overrides)
    |> fixed_map()
    |> map(&struct(schema, &1))
  end

  defp foreign_keys(schema) do
    for name <- schema.__schema__(:associations),
        %Ecto.Association.BelongsTo{owner_key: key} <-
          [schema.__schema__(:association, name)],
        do: key
  end

  defp column_value(:map, _, _, _), do: map_value()
  defp column_value({:map, _}, _, _, _), do: map_value()
  defp column_value({:array, :string}, _, _, true), do: maybe_nil(tag_list())
  defp column_value({:array, :string}, _, _, false), do: tag_list()

  defp column_value({:parameterized, {Ecto.Enum, _}}, schema, field, _),
    do: maybe_nil(member_of(Ecto.Enum.values(schema, field)))

  defp column_value(type, schema, field, _) do
    case @values[type_group(type)] do
      {data, _outside_data} ->
        maybe_nil(member_of(data))

      nil ->
        raise ArgumentError,
              "no generator for #{inspect(schema)}.#{field} of type " <>
                inspect(type)
    end
  end

  defp map_value, do: member_of([nil, %{}, %{"a" => "b"}])

  def filter_value(schema, field) do
    %Flop.FieldInfo{ecto_type: ecto_type} =
      Flop.Schema.field_info(schema, field)

    case {type_group(ecto_type), @values[type_group(ecto_type)]} do
      {:array, _} ->
        member_of(@tags)

      {:enum, _} ->
        member_of(Ecto.Enum.values(schema, field))

      {_, {data, []}} ->
        member_of(data)

      {_, {data, outside_data}} ->
        frequency([{4, member_of(data)}, {1, member_of(outside_data)}])

      {type_group, nil} ->
        raise ArgumentError,
              "no filter value for #{inspect(schema)}.#{field} of type " <>
                "group #{inspect(type_group)}"
    end
  end

  def random_case(generator), do: bind(generator, &mixed_case/1)

  defp mixed_case(values) when is_list(values),
    do: values |> Enum.map(&mixed_case/1) |> fixed_list()

  defp mixed_case(value) do
    graphemes = String.graphemes(value)

    gen all upcase <- list_of(boolean(), length: length(graphemes)) do
      graphemes
      |> Enum.zip(upcase)
      |> Enum.map_join(fn
        {grapheme, true} -> String.upcase(grapheme)
        {grapheme, false} -> grapheme
      end)
    end
  end

  defp tag_list, do: list_of(member_of(@tags), max_length: 3)
  defp maybe_nil(generator), do: frequency([{1, constant(nil)}, {4, generator}])

  def pagination_parameters(type) when type in [:offset, :page] do
    gen all val_1 <- positive_integer(),
            val_2 <- one_of([positive_integer(), constant(nil)]) do
      [a, b] = Enum.shuffle([val_1, val_2])

      case type do
        :offset -> %{offset: a, limit: b}
        :page -> %{page: a, page_size: b}
      end
    end
  end

  def pagination_parameters(type) when type in [:first, :last] do
    gen all val_1 <- positive_integer(),
            val_2 <- one_of([string(:alphanumeric), constant(nil)]) do
      case type do
        :first -> %{first: val_1, after: val_2}
        :last -> %{last: val_1, before: val_2}
      end
    end
  end

  def cursor_fields(%{__struct__: module}) do
    sortable = Flop.schema_option(module, :sortable)

    gen all sort_keys <- list_of(integer(), length: length(sortable)),
            count <- integer(1..length(sortable)) do
      sortable
      |> Enum.zip(sort_keys)
      |> Enum.sort_by(fn {_field, key} -> key end)
      |> Enum.take(count)
      |> Enum.map(fn {field, _key} -> field end)
    end
  end

  def order_directions(fields) do
    list_of(member_of(@order_directions), length: length(fields))
  end

  @doc """
  Generates a random sub string for the given string. Empty sub strings are
  filtered.
  """
  def substring(s) when is_binary(s) do
    str_length = String.length(s)

    gen all start_at <- integer(0..(str_length - 1)),
            end_at <- integer(start_at..(str_length - 1)),
            query_value = String.slice(s, start_at..end_at),
            query_value != " " do
      query_value
    end
  end

  @doc """
  Generates a random prefix for the given string. Empty prefixes are filtered.
  """
  def prefix(s) when is_binary(s) do
    str_length = String.length(s)

    gen all end_at <- integer(0..(str_length - 1)),
            query_value = String.slice(s, 0..end_at),
            query_value != " " do
      query_value
    end
  end

  @doc """
  Generates a random suffix for the given string. Empty suffixes are filtered.
  """
  def suffix(s) when is_binary(s) do
    str_length = String.length(s)

    gen all start_at <- integer(0..(str_length - 1)),
            query_value = String.slice(s, start_at..(str_length - 1)),
            query_value != " " do
      query_value
    end
  end

  @doc """
  Generates a search string consisting of two random substrings
  or a list of search strings consisting of two random substrings from the given
  string.
  """
  def search_text_or_list(s) when is_binary(s) do
    gen all string_or_list <- one_of([search_text(s), search_text_list(s)]) do
      string_or_list
    end
  end

  defp search_text_list(s) when is_binary(s) do
    str_length = String.length(s)

    gen all start_at_a <- integer(0..(str_length - 2)),
            end_at_a <- integer((start_at_a + 1)..(str_length - 1)),
            start_at_b <- integer(0..(str_length - 2)),
            end_at_b <- integer((start_at_b + 1)..(str_length - 1)),
            query_value_a <-
              s
              |> String.slice(start_at_a..end_at_a)
              |> String.trim()
              |> constant(),
            query_value_a != "",
            query_value_b <-
              s
              |> String.slice(start_at_b..end_at_b)
              |> String.trim()
              |> constant(),
            query_value_b != "" do
      [query_value_a, query_value_b]
    end
  end

  defp search_text(s) when is_binary(s) do
    gen all whitespace_character <- member_of(@whitespace),
            text_list <- search_text_list(s) do
      Enum.join(text_list, whitespace_character)
    end
  end
end
