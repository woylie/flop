defmodule Flop.TestUtil do
  @moduledoc false

  import Ecto.Query
  import Flop.Factory

  alias Ecto.Adapters.SQL.Sandbox
  alias Flop.FieldInfo
  alias Flop.Repo
  alias MyApp.Fruit
  alias MyApp.Pet

  def checkin_checkout do
    :ok = Sandbox.checkin(Repo)
    :ok = Sandbox.checkout(Repo)
  end

  @doc """
  Takes a list of items and applies filter operators on the list using
  `Enum.filter/2`.

  The function supports normal, join, compound and custom fields. The
  associations need to be preloaded if join fields are used. Custom fields need
  a `path`.

  Pass the Ecto adapter to match the case sensitivity of the like operators on
  MySQL and SQLite.
  """
  def filter_items(items, field, op, value \\ nil, ecto_adapter \\ nil)

  def filter_items([], _, _, _, _), do: []
  def filter_items(items, _, :not_in, [], _), do: items

  def filter_items(
        [struct | _] = items,
        field,
        op,
        value,
        ecto_adapter
      )
      when is_atom(field) do
    case Flop.Schema.field_info(struct.__struct__, field) do
      %FieldInfo{extra: %{type: type}} = field_info
      when type in [:normal, :join, :custom] ->
        filter_fun = match_fun(op, value, ecto_adapter)

        Enum.filter(items, fn item ->
          matches?(op, filter_fun, get_field(item, field_info))
        end)

      %FieldInfo{extra: %{type: :compound, fields: fields}} ->
        Enum.filter(
          items,
          &apply_filter_to_compound_fields(&1, fields, op, value, ecto_adapter)
        )
    end
  end

  defp apply_filter_to_compound_fields(_pet, _fields, op, _value, _ecto_adapter)
       when op in [
              :==,
              :=~,
              :<=,
              :<,
              :>=,
              :>,
              :in,
              :not_in,
              :contains,
              :not_contains
            ] do
    true
  end

  defp apply_filter_to_compound_fields(
         item,
         fields,
         :empty,
         value,
         ecto_adapter
       ) do
    filter_fun = match_fun(:empty, value, ecto_adapter)

    Enum.all?(fields, fn field ->
      field_info = Flop.Schema.field_info(item.__struct__, field)
      matches?(:empty, filter_fun, get_field(item, field_info))
    end)
  end

  defp apply_filter_to_compound_fields(
         item,
         fields,
         :like_and,
         value,
         ecto_adapter
       ) do
    value = if is_binary(value), do: String.split(value), else: value

    Enum.all?(value, fn substring ->
      filter_fun = match_fun(:like, substring, ecto_adapter)

      Enum.any?(fields, fn field ->
        field_info = Flop.Schema.field_info(item.__struct__, field)
        matches?(:like, filter_fun, get_field(item, field_info))
      end)
    end)
  end

  defp apply_filter_to_compound_fields(
         item,
         fields,
         :ilike_and,
         value,
         ecto_adapter
       ) do
    value = if is_binary(value), do: String.split(value), else: value

    Enum.all?(value, fn substring ->
      filter_fun = match_fun(:ilike, substring, ecto_adapter)

      Enum.any?(fields, fn field ->
        field_info = Flop.Schema.field_info(item.__struct__, field)
        matches?(:ilike, filter_fun, get_field(item, field_info))
      end)
    end)
  end

  defp apply_filter_to_compound_fields(
         item,
         fields,
         :like_or,
         value,
         ecto_adapter
       ) do
    value = if is_binary(value), do: String.split(value), else: value

    Enum.any?(value, fn substring ->
      filter_fun = match_fun(:like, substring, ecto_adapter)

      Enum.any?(fields, fn field ->
        field_info = Flop.Schema.field_info(item.__struct__, field)
        matches?(:like, filter_fun, get_field(item, field_info))
      end)
    end)
  end

  defp apply_filter_to_compound_fields(
         item,
         fields,
         :ilike_or,
         value,
         ecto_adapter
       ) do
    value = if is_binary(value), do: String.split(value), else: value

    Enum.any?(value, fn substring ->
      filter_fun = match_fun(:ilike, substring, ecto_adapter)

      Enum.any?(fields, fn field ->
        field_info = Flop.Schema.field_info(item.__struct__, field)
        matches?(:ilike, filter_fun, get_field(item, field_info))
      end)
    end)
  end

  defp apply_filter_to_compound_fields(item, fields, op, value, ecto_adapter) do
    filter_fun = match_fun(op, value, ecto_adapter)

    Enum.any?(fields, fn field ->
      field_info = Flop.Schema.field_info(item.__struct__, field)
      matches?(op, filter_fun, get_field(item, field_info))
    end)
  end

  defp get_field(pet, %FieldInfo{extra: %{type: :normal, field: field}}),
    do: Map.fetch!(pet, field)

  defp get_field(item, %FieldInfo{extra: %{type: :custom, path: [field]}}),
    do: Map.fetch!(item, field)

  defp get_field(pet, %FieldInfo{extra: %{type: type, path: [a, b]}})
       when type in [:join, :custom] do
    case Map.fetch!(pet, a) do
      nil -> nil
      assoc -> Map.fetch!(assoc, b)
    end
  end

  defp matches?(op, _filter_fun, nil) when op not in [:empty, :not_empty],
    do: false

  defp matches?(_op, filter_fun, value), do: filter_fun.(value)

  @case_insensitive_like [:mysql, :sqlite]

  defp match_fun(:==, v, _), do: &(&1 == v)
  defp match_fun(:!=, v, _), do: &(&1 != v)
  defp match_fun(:empty, _, _), do: &empty?(&1)
  defp match_fun(:not_empty, _, _), do: &(!empty?(&1))
  defp match_fun(:<=, v, _), do: &(compare(&1, v) in [:lt, :eq])
  defp match_fun(:<, v, _), do: &(compare(&1, v) == :lt)
  defp match_fun(:>, v, _), do: &(compare(&1, v) == :gt)
  defp match_fun(:>=, v, _), do: &(compare(&1, v) in [:gt, :eq])
  defp match_fun(:in, v, _), do: &(&1 in v)
  defp match_fun(:not_in, v, _), do: &(&1 not in v)
  defp match_fun(:contains, v, _), do: &(v in &1)
  defp match_fun(:not_contains, v, _), do: &(v not in &1)

  defp match_fun(:like, v, adapter) when adapter in @case_insensitive_like do
    v = String.downcase(v)
    &(String.downcase(&1) =~ v)
  end

  defp match_fun(:like, v, _), do: &(&1 =~ v)

  defp match_fun(:not_like, v, adapter)
       when adapter in @case_insensitive_like do
    v = String.downcase(v)
    &(String.downcase(&1) =~ v == false)
  end

  defp match_fun(:not_like, v, _), do: &(&1 =~ v == false)
  defp match_fun(:=~, v, ecto_adapter), do: match_fun(:ilike, v, ecto_adapter)

  defp match_fun(:ilike, v, _) do
    v = String.downcase(v)
    &(String.downcase(&1) =~ v)
  end

  defp match_fun(:not_ilike, v, _) do
    v = String.downcase(v)
    &(String.downcase(&1) =~ v == false)
  end

  defp match_fun(:like_and, v, adapter)
       when adapter in @case_insensitive_like and is_binary(v) do
    values = v |> String.downcase() |> String.split()
    &Enum.all?(values, fn v -> String.downcase(&1) =~ v end)
  end

  defp match_fun(:like_and, v, adapter)
       when adapter in @case_insensitive_like do
    values = Enum.map(v, &String.downcase/1)
    &Enum.all?(values, fn v -> String.downcase(&1) =~ v end)
  end

  defp match_fun(:like_and, v, _) when is_binary(v) do
    values = String.split(v)
    &Enum.all?(values, fn v -> &1 =~ v end)
  end

  defp match_fun(:like_and, v, _), do: &Enum.all?(v, fn v -> &1 =~ v end)

  defp match_fun(:like_or, v, adapter)
       when adapter in @case_insensitive_like and is_binary(v) do
    values = v |> String.downcase() |> String.split()
    &Enum.any?(values, fn v -> String.downcase(&1) =~ v end)
  end

  defp match_fun(:like_or, v, adapter)
       when adapter in @case_insensitive_like do
    values = Enum.map(v, &String.downcase/1)
    &Enum.any?(values, fn v -> String.downcase(&1) =~ v end)
  end

  defp match_fun(:like_or, v, _) when is_binary(v) do
    values = String.split(v)
    &Enum.any?(values, fn v -> &1 =~ v end)
  end

  defp match_fun(:like_or, v, _), do: &Enum.any?(v, fn v -> &1 =~ v end)

  defp match_fun(:ilike_and, v, _) when is_binary(v) do
    values = v |> String.downcase() |> String.split()
    &Enum.all?(values, fn v -> String.downcase(&1) =~ v end)
  end

  defp match_fun(:ilike_and, v, _) do
    values = Enum.map(v, &String.downcase/1)
    &Enum.all?(values, fn v -> String.downcase(&1) =~ v end)
  end

  defp match_fun(:ilike_or, v, _) when is_binary(v) do
    values = v |> String.downcase() |> String.split()
    &Enum.any?(values, fn v -> String.downcase(&1) =~ v end)
  end

  defp match_fun(:ilike_or, v, _) do
    values = Enum.map(v, &String.downcase/1)
    &Enum.any?(values, fn v -> String.downcase(&1) =~ v end)
  end

  defp match_fun(:starts_with, v, _) do
    v = String.downcase(v)
    &String.starts_with?(String.downcase(&1), v)
  end

  defp match_fun(:ends_with, v, _) do
    v = String.downcase(v)
    &String.ends_with?(String.downcase(&1), v)
  end

  defp compare(%module{} = a, %module{} = b), do: module.compare(a, b)
  defp compare(a, b) when a < b, do: :lt
  defp compare(a, b) when a > b, do: :gt
  defp compare(_, _), do: :eq

  defp empty?(nil), do: true
  defp empty?([]), do: true
  defp empty?(map) when map == %{}, do: true
  defp empty?(_), do: false

  def insert_and_sort(items) do
    items |> Enum.map(&insert/1) |> Enum.sort_by(& &1.id)
  end

  @doc """
  Queries all pets using `Flop.all`. Preloads the owners. The rows come back
  sorted by Pet ID, which is the schema's tiebreaker.
  """
  def query_pets_with_owners(params, opts \\ []) do
    flop =
      Flop.validate!(params,
        for: Pet,
        max_limit: 999_999_999,
        default_limit: 999_999_999
      )

    q =
      Pet
      |> join(:left, [p], o in assoc(p, :owner), as: :owner)
      |> preload(:owner)

    opts = opts |> Keyword.take([:extra_opts]) |> Keyword.put(:for, Pet)

    Flop.all(q, flop, opts)
  end

  def fruits_with_farms_query do
    Fruit
    |> join(:left, [f], farm in assoc(f, :farm), as: :farm)
    |> preload(:farm)
  end

  @doc """
  Queries all fruits using `Flop.all`. Preloads the farms and sorts by
  Fruit ID.
  """
  def query_fruits_with_farms(params, opts \\ []) do
    flop_opts = [
      for: Fruit,
      max_limit: 999_999_999,
      default_limit: 999_999_999
    ]

    params = Map.merge(params, %{order_by: [:id], order_directions: [:asc]})
    flop = Flop.validate!(params, flop_opts)

    q =
      Fruit
      |> join(:left, [f], farm in assoc(f, :farm), as: :farm)
      |> preload(:farm)

    opts = Keyword.merge(flop_opts, Keyword.take(opts, [:extra_opts]))
    Flop.all(q, flop, opts)
  end

  @doc """
  A helper that transforms changeset errors into a map of messages.

      assert {:error, changeset} = Accounts.create_user(%{password: "short"})
      assert "password is too short" in errors_on(changeset).password
      assert %{password: ["password is too short"]} = errors_on(changeset)

  Brought to you by Phoenix.
  """
  def errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end
end
