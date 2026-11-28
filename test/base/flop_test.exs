defmodule FlopTest do
  use ExUnit.Case, async: true

  import Ecto.Query

  alias __MODULE__.TestProvider
  alias Flop.Meta
  alias MyApp.Fruit
  alias MyApp.Pet
  alias MyApp.Vegetable

  defmodule TestProvider do
    use Flop, repo: Flop.Repo, default_limit: 35
  end

  defmodule TestProviderWithoutLimit do
    use Flop, repo: Flop.Repo, default_limit: false
  end

  defmodule StubRepo do
    def all(_query, opts) do
      send(self(), {__MODULE__, :all, opts})
      []
    end
  end

  defmodule OtherStubRepo do
    def all(_query, opts) do
      send(self(), {__MODULE__, :all, opts})
      []
    end
  end

  defmodule BackendWithSmallCursorSize do
    use Flop, repo: Flop.Repo, max_cursor_size: 10
  end

  defmodule BackendWithQueryOpts do
    use Flop, repo: FlopTest.StubRepo, query_opts: [prefix: "backend"]
  end

  defmodule BackendWithNestedAdapterOpts do
    use Flop,
      adapter_opts: [
        repo: FlopTest.StubRepo,
        query_opts: [prefix: "backend", timeout: 1000]
      ]
  end

  defmodule DefaultFilterPet do
    use Ecto.Schema
    use Flop.Schema

    @flop_options [
      filterable: [:name, :age, :species, :weight],
      sortable: [:name],
      default_filters: [%Flop.Filter{field: :species, value: "cat"}]
    ]

    @primary_key {:id, :id, autogenerate: true}
    schema "pets" do
      field :name, :string
      field :age, :integer
      field :species, :string
      field :weight, :decimal
    end
  end

  defmodule DefaultFilterRangePet do
    use Ecto.Schema
    use Flop.Schema

    @flop_options [
      filterable: [:name, :age],
      sortable: [:name],
      default_filters: [
        %Flop.Filter{field: :age, op: :>=, value: 1},
        %Flop.Filter{field: :age, op: :<=, value: 10}
      ]
    ]

    @primary_key {:id, :id, autogenerate: true}
    schema "pets" do
      field :name, :string
      field :age, :integer
    end
  end

  defmodule UUIDAdapter do
    def loaders(:binary_id, type), do: [Ecto.UUID, type]
  end

  defmodule UUIDRepo do
    def __adapter__, do: UUIDAdapter
  end

  defmodule RuntimeCastDefaultFilterPet do
    use Ecto.Schema
    use Flop.Schema

    @flop_options [
      filterable: [:owner_id, :owner_age],
      sortable: [],
      default_filters: [
        %Flop.Filter{
          field: :owner_id,
          value: "A0EEBC99-9C0B-4EF8-BB6D-6BB9BD380A11"
        },
        %Flop.Filter{field: :owner_age, op: :>=, value: "3"}
      ],
      join_fields: [
        owner_age: [
          binding: :owner,
          field: :age,
          ecto_type: {:from_schema, DefaultFilterPet, :age}
        ]
      ]
    ]

    schema "pets" do
      field :owner_id, :binary_id
    end
  end

  describe "validate/1" do
    test "returns Flop struct" do
      assert Flop.validate(%Flop{}) == {:ok, %Flop{limit: 50}}
      assert Flop.validate(%{}) == {:ok, %Flop{limit: 50}}
    end

    test "returns error if parameters are invalid" do
      assert {:error, %Meta{} = meta} =
               Flop.validate(
                 %{
                   limit: -1,
                   filters: [
                     %{field: :name},
                     %{field: :seed_count, op: "approx"}
                   ]
                 },
                 for: Fruit
               )

      assert meta.flop == %Flop{}
      assert meta.schema == Fruit

      assert meta.params == %{
               "limit" => -1,
               "filters" => [
                 %{"field" => :name},
                 %{"field" => :seed_count, "op" => "approx"}
               ]
             }

      assert [{"must be greater than %{number}", _}] =
               Keyword.get(meta.errors, :limit)

      assert [[], [op: [{"is invalid", _}]]] =
               Keyword.get(meta.errors, :filters)
    end

    test "returns error for struct values" do
      assert {:error, %Meta{} = meta} =
               Flop.validate(
                 %{filters: [%{field: :age, op: :>=, value: ~D[2015-01-01]}]},
                 for: Pet
               )

      assert meta.params == %{
               "filters" => [
                 %{"field" => :age, "op" => :>=, "value" => ~D[2015-01-01]}
               ]
             }
    end

    test "returns error if operator is not allowed for field" do
      assert {:error, %Meta{} = meta} =
               Flop.validate(
                 %{filters: [%{field: :seed_count, op: "=~", value: 20}]},
                 for: Fruit
               )

      assert meta.flop == %Flop{}
      assert meta.schema == Fruit

      assert meta.params == %{
               "filters" => [
                 %{"field" => :seed_count, "op" => "=~", "value" => 20}
               ]
             }

      assert [
               [
                 op: [
                   {"is invalid",
                    [
                      allowed_operators: [
                        :==,
                        :!=,
                        :empty,
                        :not_empty,
                        :<=,
                        :<,
                        :>=,
                        :>,
                        :in,
                        :not_in
                      ]
                    ]}
                 ]
               ]
             ] = Keyword.get(meta.errors, :filters)
    end

    test "returns error for non-string value with a pattern operator" do
      for op <- [:=~, :like, :not_like, :ilike, :not_ilike],
          value <- [["8"], %{"a" => "8"}, 8] do
        assert {:error, %Meta{} = meta} =
                 Flop.validate(%{
                   filters: [%{field: :name, op: op, value: value}]
                 })

        assert [[value: [{"is invalid", _}]]] =
                 Keyword.get(meta.errors, :filters)
      end
    end

    test "accepts string value with a pattern operator on an untyped field" do
      assert {:ok, %Flop{filters: [filter]}} =
               Flop.validate(%{
                 filters: [%{field: :name, op: :like, value: "8"}]
               })

      assert filter.value == "8"
    end

    test "returns filter params as list if passed as a map" do
      assert {:error, %Meta{} = meta} =
               Flop.validate(
                 %{
                   limit: -1,
                   filters: %{
                     "0" => %{field: :name},
                     "1" => %{field: :age, op: "approx"}
                   }
                 },
                 for: Pet
               )

      assert meta.params == %{
               "limit" => -1,
               "filters" => [
                 %{"field" => :name},
                 %{"field" => :age, "op" => "approx"}
               ]
             }
    end

    test "requires limit for pagination" do
      assert {:error, %Meta{} = meta} =
               TestProviderWithoutLimit.validate(%{})

      assert [{"can't be blank", _}] = meta.errors[:limit]
    end

    test "does not require limit if pagination is disabled" do
      assert {:ok, _} =
               TestProviderWithoutLimit.validate(%{}, pagination: false)
    end
  end

  describe "default_filters" do
    test "applies default filters if no filters are set" do
      assert %Flop{
               filters: [%Flop.Filter{field: :species, op: :==, value: "cat"}]
             } = Flop.validate!(%{}, for: DefaultFilterPet)
    end

    test "does not apply a default filter if a filter for the field is set" do
      for op <- [:==, :!=] do
        assert %Flop{
                 filters: [%Flop.Filter{field: :species, op: ^op, value: "dog"}]
               } =
                 Flop.validate!(
                   %{filters: [%{field: :species, op: op, value: "dog"}]},
                   for: DefaultFilterPet
                 )
      end
    end

    test "applies default filters alongside filters for other fields" do
      assert %Flop{filters: filters} =
               Flop.validate!(
                 %{filters: [%{field: :age, op: :>, value: 3}]},
                 for: DefaultFilterPet
               )

      assert filters == [
               %Flop.Filter{field: :age, op: :>, value: 3},
               %Flop.Filter{field: :species, op: :==, value: "cat"}
             ]
    end

    test "applies default filters for multiple filters on the same field" do
      assert %Flop{filters: filters} =
               Flop.validate!(
                 %{
                   filters: [
                     %{field: :age, op: :>=, value: 5},
                     %{field: :age, op: :<=, value: 10}
                   ]
                 },
                 for: DefaultFilterRangePet
               )

      assert filters == [
               %Flop.Filter{field: :age, op: :>=, value: 5},
               %Flop.Filter{field: :age, op: :<=, value: 10}
             ]
    end

    test "casts the value to the field type" do
      assert %Flop{filters: [%Flop.Filter{field: :age, value: 8}]} =
               Flop.validate!(%{},
                 for: DefaultFilterPet,
                 default_filters: [%Flop.Filter{field: :age, value: "8"}]
               )
    end

    test "does not duplicate default filters when revalidating a Flop struct" do
      flop = Flop.validate!(%{}, for: DefaultFilterPet)

      assert %Flop{filters: [filter]} =
               Flop.validate!(flop, for: DefaultFilterPet)

      assert filter == %Flop.Filter{field: :species, op: :==, value: "cat"}
    end

    test "does not count default filters towards max_filters" do
      assert %Flop{filters: filters} =
               Flop.validate!(
                 %{filters: [%{field: :name, value: "George"}]},
                 for: DefaultFilterPet,
                 max_filters: 1
               )

      assert length(filters) == 2
    end

    test "does not count resubmitted defaults for the same field towards max_filters" do
      opts = [for: DefaultFilterRangePet, max_filters: 1]
      flop = Flop.validate!(%{}, opts)

      assert %Flop{filters: filters} = Flop.validate!(flop, opts)
      assert filters == flop.filters
    end

    test "keeps resubmitted defaults when replacing filters over max_filters" do
      assert %Flop{filters: filters} =
               Flop.validate!(
                 %{
                   filters: [
                     %{field: :age, op: :>=, value: 5},
                     %{field: :age, op: :<=, value: 10},
                     %{field: :name, value: "George"}
                   ]
                 },
                 for: DefaultFilterRangePet,
                 max_filters: 1,
                 replace_invalid_params: true
               )

      assert filters == [
               %Flop.Filter{field: :age, op: :>=, value: 5},
               %Flop.Filter{field: :age, op: :<=, value: 10}
             ]
    end

    test "leaves schema defaults with a runtime-dependent type uncast" do
      filters =
        Flop.schema_option(RuntimeCastDefaultFilterPet, :default_filters)

      assert filters ==
               [
                 %Flop.Filter{
                   field: :owner_id,
                   value: "A0EEBC99-9C0B-4EF8-BB6D-6BB9BD380A11"
                 },
                 %Flop.Filter{field: :owner_age, op: :>=, value: "3"}
               ]
    end

    test "casts schema defaults with a runtime-dependent type at runtime" do
      opts = [for: RuntimeCastDefaultFilterPet, repo: UUIDRepo, max_filters: 1]
      flop = Flop.validate!(%{}, opts)

      assert flop.filters == [
               %Flop.Filter{
                 field: :owner_id,
                 op: :==,
                 value: "a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11"
               },
               %Flop.Filter{field: :owner_age, op: :>=, value: 3}
             ]

      # resubmitted defaults match the cast defaults
      assert Flop.validate!(flop_params(flop), opts) == flop
    end

    test "raises if the default filter value is empty after casting" do
      for value <- ["", "  "] do
        assert_raise ArgumentError, ~r/invalid default filter/, fn ->
          Flop.validate(%{},
            for: DefaultFilterPet,
            default_filters: [%Flop.Filter{field: :name, value: value}]
          )
        end
      end
    end

    test "matches resubmitted decimal defaults regardless of precision" do
      assert %Flop{filters: filters} =
               Flop.validate!(
                 %{
                   filters: [
                     %{field: :weight, value: "1.0"},
                     %{field: :name, value: "George"}
                   ]
                 },
                 for: DefaultFilterPet,
                 default_filters: [%Flop.Filter{field: :weight, value: "1.00"}],
                 max_filters: 1
               )

      assert [%Flop.Filter{field: :weight}, %Flop.Filter{field: :name}] =
               filters
    end

    test "applies default filter if an invalid filter is removed" do
      assert %Flop{
               filters: [%Flop.Filter{field: :species, op: :==, value: "cat"}]
             } =
               Flop.validate!(
                 %{filters: [%{field: :species, value: 5}]},
                 for: DefaultFilterPet,
                 replace_invalid_params: true
               )
    end

    test "does not apply default filters if the parameters are invalid" do
      assert {:error, %Meta{errors: errors}} =
               Flop.validate(
                 %{filters: [%{field: :age, value: "x"}]},
                 for: DefaultFilterPet
               )

      assert [filters: [[value: [{"is invalid", _}]]]] = errors
    end

    test "can be overridden at the call site" do
      assert %Flop{
               filters: [%Flop.Filter{field: :name, op: :==, value: "George"}]
             } =
               Flop.validate!(%{},
                 for: DefaultFilterPet,
                 default_filters: [%Flop.Filter{field: :name, value: "George"}]
               )
    end

    test "can be disabled at the call site" do
      assert %Flop{filters: []} =
               Flop.validate!(%{},
                 for: DefaultFilterPet,
                 default_filters: false
               )
    end

    test "raises if the default filter value is invalid" do
      assert_raise ArgumentError, ~r/invalid default filter/, fn ->
        Flop.validate(%{},
          for: DefaultFilterPet,
          default_filters: [%Flop.Filter{field: :age, value: "eight"}]
        )
      end
    end

    test "raises if the default filter has no value" do
      assert_raise ArgumentError, ~r/invalid default filter/, fn ->
        Flop.validate(%{},
          for: DefaultFilterPet,
          default_filters: [%Flop.Filter{field: :species, op: :empty}]
        )
      end
    end

    test "raises if a default filter field is not filterable" do
      assert_raise ArgumentError, ~r/invalid default filter/, fn ->
        Flop.validate(%{}, for: DefaultFilterPet, filterable: [:name])
      end
    end

    test "supports custom operators" do
      assert %Flop{
               filters: [%Flop.Filter{field: :age, op: :>=, value: 8}]
             } =
               Flop.validate!(%{},
                 for: DefaultFilterPet,
                 default_filters: [%Flop.Filter{field: :age, op: :>=, value: 8}]
               )
    end

    test "raises if the default filter operator is not allowed" do
      assert_raise ArgumentError, ~r/invalid default filter/, fn ->
        Flop.validate(%{},
          for: DefaultFilterPet,
          default_filters: [
            %Flop.Filter{field: :age, op: :=~, value: "8"}
          ]
        )
      end
    end

    test "raises for invalid entries" do
      assert_raise ArgumentError, ~r/invalid default filter/, fn ->
        Flop.validate(%{},
          for: DefaultFilterPet,
          default_filters: [%{field: :age}]
        )
      end
    end

    test "raises if the call-site option is not a list" do
      assert_raise ArgumentError, ~r/invalid default filters/, fn ->
        Flop.validate(%{},
          for: DefaultFilterPet,
          default_filters: %{species: "cat"}
        )
      end
    end

    test "applies default filter if the client submits an empty value for the field" do
      for value <- ["", nil, " "] do
        assert %Flop{filters: filters} =
                 Flop.validate!(
                   %{filters: [%{field: :species, value: value}]},
                   for: DefaultFilterPet
                 )

        assert filters == [
                 %Flop.Filter{field: :species, op: :==, value: nil},
                 %Flop.Filter{field: :species, op: :==, value: "cat"}
               ]
      end
    end

    test "does not fail max_filters validation when the default filter is submitted back" do
      opts = [for: DefaultFilterPet, max_filters: 1]

      flop =
        Flop.validate!(%{filters: [%{field: :name, value: "George"}]}, opts)

      assert {:ok, %Flop{}} = Flop.validate(flop_params(flop), opts)
    end

    test "does not fail max_filters validation when the default filter is submitted back with a cast value" do
      opts = [
        for: DefaultFilterPet,
        default_filters: [%Flop.Filter{field: :age, value: "8"}],
        max_filters: 1
      ]

      flop =
        Flop.validate!(%{filters: [%{field: :name, value: "George"}]}, opts)

      assert {:ok, ^flop} = Flop.validate(flop_params(flop), opts)
    end

    test "does not count a default filter submitted without an operator towards max_filters" do
      assert %Flop{filters: filters} =
               Flop.validate!(
                 %{
                   filters: [
                     %{field: :species, value: "cat"},
                     %{field: :name, value: "George"}
                   ]
                 },
                 for: DefaultFilterPet,
                 max_filters: 1
               )

      assert length(filters) == 2
    end

    test "applies default filters when filtering is disabled" do
      assert %Flop{
               filters: [%Flop.Filter{field: :species, op: :==, value: "cat"}]
             } =
               Flop.validate!(%{}, for: DefaultFilterPet, filtering: false)
    end

    test "counts a resubmitted default filter towards max_filters when defaults are disabled" do
      opts = [for: DefaultFilterPet, max_filters: 1]

      flop =
        Flop.validate!(%{filters: [%{field: :name, value: "George"}]}, opts)

      assert {:error, %Meta{errors: errors}} =
               Flop.validate(
                 flop_params(flop),
                 [default_filters: false] ++ opts
               )

      assert [{message, _}] = Keyword.get(errors, :filters)
      assert message =~ "must have at most"
    end
  end

  describe "paginate/3" do
    test "raises for an after cursor above max_cursor_size" do
      cursor = Flop.Cursor.encode(%{age: 5, id: 1})

      assert_raise Flop.InvalidCursorError, fn ->
        Flop.paginate(Pet, %Flop{first: 1, after: cursor, order_by: [:age]},
          for: Pet,
          max_cursor_size: 10
        )
      end
    end

    test "raises for a before cursor above max_cursor_size" do
      cursor = Flop.Cursor.encode(%{age: 5, id: 1})

      assert_raise Flop.InvalidCursorError, fn ->
        Flop.paginate(Pet, %Flop{last: 1, before: cursor, order_by: [:age]},
          for: Pet,
          max_cursor_size: 10
        )
      end
    end

    test "raises for a cursor above the max_cursor_size of a backend module" do
      cursor = Flop.Cursor.encode(%{age: 5, id: 1})
      flop = %Flop{first: 1, after: cursor, order_by: [:age]}

      assert_raise Flop.InvalidCursorError, fn ->
        BackendWithSmallCursorSize.paginate(Pet, flop, for: Pet)
      end
    end
  end

  describe "validate!/1" do
    test "returns a flop struct" do
      assert Flop.validate!(%Flop{}) == %Flop{limit: 50}
      assert Flop.validate!(%{}) == %Flop{limit: 50}
    end

    test "raises if params are invalid" do
      error =
        assert_raise Flop.InvalidParamsError, fn ->
          Flop.validate!(%{
            limit: -1,
            filters: [%{field: :name}, %{field: :age, op: "approx"}]
          })
        end

      assert error.params ==
               %{
                 "limit" => -1,
                 "filters" => [
                   %{"field" => :name},
                   %{"field" => :age, "op" => "approx"}
                 ]
               }

      assert [{"must be greater than %{number}", _}] =
               Keyword.get(error.errors, :limit)

      assert [[], [op: [{"is invalid", _}]]] =
               Keyword.get(error.errors, :filters)
    end

    test "leaves the parameter values out of the message" do
      error =
        assert_raise Flop.InvalidParamsError, fn ->
          Flop.validate!(
            %{
              limit: -1,
              filters: [%{field: :seed_count, op: :==, value: "secret-value"}]
            },
            for: Fruit
          )
        end

      message = Exception.message(error)

      assert message =~ "must be greater than %{number}"
      assert message =~ "limit:"
      assert message =~ "value:"
      refute message =~ "secret-value"
    end
  end

  describe "adapter options with a backend module" do
    test "merges query_opts passed at the call site over the backend's" do
      BackendWithQueryOpts.all(Pet, %Flop{}, query_opts: [timeout: 30_000])
      assert_received {StubRepo, :all, opts}
      assert Enum.sort(opts) == [prefix: "backend", timeout: 30_000]
    end

    test "a repo passed at the call site overrides the backend's" do
      BackendWithQueryOpts.all(Pet, %Flop{}, repo: OtherStubRepo)
      assert_received {OtherStubRepo, :all, opts}
      assert Enum.sort(opts) == [prefix: "backend"]
    end

    test "merges nested adapter_opts over the backend's" do
      BackendWithQueryOpts.all(Pet, %Flop{},
        adapter_opts: [repo: OtherStubRepo, query_opts: [timeout: 30_000]]
      )

      assert_received {OtherStubRepo, :all, opts}
      assert Enum.sort(opts) == [prefix: "backend", timeout: 30_000]
    end

    test "applies call site options without a backend" do
      Flop.all(Pet, %Flop{}, repo: StubRepo, query_opts: [timeout: 30_000])
      assert_received {StubRepo, :all, opts}
      assert Enum.sort(opts) == [timeout: 30_000]
    end

    test "merges over a backend declared with nested adapter_opts" do
      BackendWithNestedAdapterOpts.all(Pet, %Flop{},
        query_opts: [timeout: 30_000]
      )

      assert_received {StubRepo, :all, opts}
      assert Enum.sort(opts) == [prefix: "backend", timeout: 30_000]
    end
  end

  describe "adapter_opts/1" do
    test "call site options win over the backend" do
      opts = [backend: BackendWithQueryOpts, repo: OtherStubRepo]
      assert Flop.adapter_opts(opts)[:repo] == OtherStubRepo
    end

    test "a root key wins over the same key nested in adapter_opts" do
      opts = [repo: OtherStubRepo, adapter_opts: [repo: StubRepo]]
      assert Flop.adapter_opts(opts)[:repo] == OtherStubRepo
    end

    test "query_opts merge key by key across all levels" do
      opts = [
        backend: BackendWithNestedAdapterOpts,
        adapter_opts: [query_opts: [timeout: 2000]],
        query_opts: [prefix: "call site"]
      ]

      assert Enum.sort(Flop.adapter_opts(opts)[:query_opts]) ==
               [prefix: "call site", timeout: 2000]
    end

    test "falls back to the application environment" do
      assert Flop.adapter_opts([])[:repo] == Flop.Repo
    end
  end

  describe "meta/3" do
    test "returns meta struct without limit" do
      assert %Meta{} = meta = Flop.meta([], %Flop{offset: 10}, count: 100)
      assert meta.current_offset == 10
      assert meta.current_page == 1
      assert meta.page_size == nil
      assert meta.previous_offset == nil
      assert meta.total_pages == 1
    end

    test "returns meta struct without page size" do
      assert %Meta{} = meta = Flop.meta([], %Flop{page: 3}, count: 100)
      assert meta.current_offset == 0
      assert meta.current_page == 3
    end
  end

  describe "aliases/2" do
    test "returns alias fields" do
      assert Flop.aliases(%Flop{order_by: [:name, :pet_count]}, MyApp.Owner) ==
               [:pet_count]
    end

    test "returns empty list if order_by is nil" do
      assert Flop.aliases(%Flop{order_by: nil}, MyApp.Owner) == []
    end
  end

  describe "named_bindings/3" do
    test "includes the binding of a tiebreaker field" do
      opts = [tiebreaker: [asc: :owner_name]]

      assert Flop.named_bindings(%Flop{first: 2}, Pet, opts) == [:owner]

      opts = [order: false] ++ opts
      assert Flop.named_bindings(%Flop{first: 2}, Pet, opts) == []
    end

    test "returns used binding names with order_by and filters" do
      flop = %Flop{
        filters: [
          # join fields
          %Flop.Filter{field: :owner_age, op: :==, value: 5},
          %Flop.Filter{field: :owner_name, op: :==, value: "George"},
          # compound field
          %Flop.Filter{field: :full_name, op: :==, value: "George the Dog"}
        ],
        # join field and normal field
        order_by: [:owner_name, :age]
      }

      assert Flop.named_bindings(flop, Pet) == [:owner]
    end

    test "allows disabling order fields" do
      flop = %Flop{order_by: [:owner_name, :age]}
      assert Flop.named_bindings(flop, Pet, order: false) == []
      assert Flop.named_bindings(flop, Pet, order: true) == [:owner]
    end

    test "returns used binding names with order_by" do
      flop = %Flop{
        # join field and normal field
        order_by: [:owner_name, :age]
      }

      assert Flop.named_bindings(flop, Pet) == [:owner]
    end

    test "returns used binding names with filters" do
      flop = %Flop{
        filters: [
          # join fields
          %Flop.Filter{field: :owner_age, op: :==, value: 5},
          %Flop.Filter{field: :owner_name, op: :==, value: "George"},
          # compound field
          %Flop.Filter{field: :full_name, op: :==, value: "George the Dog"}
        ]
      }

      assert Flop.named_bindings(flop, Pet) == [:owner]
    end

    test "returns used binding names with custom filter using bindings opt" do
      flop = %Flop{
        filters: [
          %Flop.Filter{field: :with_bindings, op: :==, value: 5}
        ]
      }

      assert Flop.named_bindings(flop, Vegetable) == [:curious]
    end

    test "returns empty list if no join fields are used" do
      flop = %Flop{
        filters: [
          # compound field
          %Flop.Filter{field: :full_name, op: :==, value: "George the Dog"}
        ],
        # normal field
        order_by: [:age]
      }

      assert Flop.named_bindings(flop, Pet) == []
    end

    test "returns empty list if there are no filters and order fields" do
      assert Flop.named_bindings(%Flop{}, Pet) == []
    end
  end

  describe "with_named_bindings/4" do
    test "adds necessary bindings to query" do
      query = Pet
      opts = [for: Pet]

      flop = %Flop{
        filters: [
          # join fields
          %Flop.Filter{field: :owner_age, op: :==, value: 5},
          %Flop.Filter{field: :owner_name, op: :==, value: "George"},
          # compound field
          %Flop.Filter{field: :full_name, op: :==, value: "George the Dog"}
        ],
        # join field and normal field
        order_by: [:owner_name, :age]
      }

      fun = fn q, :owner ->
        join(q, :left, [p], o in assoc(p, :owner), as: :owner)
      end

      new_query = Flop.with_named_bindings(query, flop, fun, opts)
      assert Ecto.Query.has_named_binding?(new_query, :owner)
    end

    test "allows disabling order fields" do
      query = Pet
      flop = %Flop{order_by: [:owner_name, :age]}

      fun = fn q, :owner ->
        join(q, :left, [p], o in assoc(p, :owner), as: :owner)
      end

      opts = [for: Pet, order: false]
      new_query = Flop.with_named_bindings(query, flop, fun, opts)
      assert new_query == query

      opts = [for: Pet, order: true]
      new_query = Flop.with_named_bindings(query, flop, fun, opts)
      assert Ecto.Query.has_named_binding?(new_query, :owner)
    end

    test "returns query unchanged if no bindings are required" do
      query = Pet
      opts = [for: Pet]

      assert Flop.with_named_bindings(
               query,
               %Flop{},
               fn _, _ -> nil end,
               opts
             ) == query
    end
  end

  describe "narrowing sortable and filterable at the call site" do
    test "restricts an endpoint to a subset of the schema" do
      assert {:ok, _} =
               Flop.validate(%{order_by: [:name]},
                 for: Fruit,
                 sortable: [:name]
               )

      assert {:error, _} =
               Flop.validate(%{order_by: [:seed_count]},
                 for: Fruit,
                 sortable: [:name]
               )

      assert {:ok, _} =
               Flop.validate(%{filters: [%{field: :name, op: :==, value: "a"}]},
                 for: Fruit,
                 filterable: [:name]
               )

      assert {:error, _} =
               Flop.validate(
                 %{filters: [%{field: :seed_count, op: :==, value: 1}]},
                 for: Fruit,
                 filterable: [:name]
               )
    end

    test "cannot reach a field the schema excludes" do
      assert {:error, _} =
               Flop.validate(%{order_by: [:family_name]},
                 for: Pet,
                 sortable: [:family_name]
               )

      assert {:error, _} =
               Flop.validate(
                 %{filters: [%{field: :family_name, op: :==, value: "a"}]},
                 for: Pet,
                 filterable: [:family_name]
               )
    end

    test "an empty list allows nothing" do
      assert {:error, _} =
               Flop.validate(%{order_by: [:name]}, for: Pet, sortable: [])

      assert {:error, _} =
               Flop.validate(%{filters: [%{field: :name, op: :==, value: "a"}]},
                 for: Pet,
                 filterable: []
               )
    end

    test "keeps the schema's order whatever order the call site uses" do
      assert {:ok, %Flop{order_by: [:age, :name]}} =
               Flop.validate(%{order_by: [:age, :name]},
                 for: Pet,
                 sortable: [:age, :name]
               )
    end

    test "narrowing applies to cursor order fields too" do
      assert {:error, _} =
               Flop.validate(%{first: 2, order_by: [:age]},
                 for: Pet,
                 sortable: [:name]
               )
    end
  end

  describe "pagination navigation" do
    @page_functions [
      {:to_previous_page, 1, "Flop.to_previous_page/1"},
      {:to_next_page, 2, "Flop.to_next_page/2"}
    ]

    @offset_functions [
      {:to_previous_offset, 1, "Flop.to_previous_offset/1"},
      {:to_next_offset, 2, "Flop.to_next_offset/2"}
    ]

    test "the page functions raise for another pagination type" do
      for {fun, arity, name} <- @page_functions,
          flop <- [%Flop{first: 10, after: "abc"}, %Flop{limit: 10, offset: 20}] do
        args = if arity == 1, do: [flop], else: [flop, nil]

        error = assert_raise ArgumentError, fn -> apply(Flop, fun, args) end

        assert Exception.message(error) =~
                 "#{name} expects page-based pagination"
      end
    end

    test "the offset functions raise for another pagination type" do
      for {fun, arity, name} <- @offset_functions,
          flop <- [
            %Flop{first: 10, after: "abc"},
            %Flop{page: 2, page_size: 10}
          ] do
        args = if arity == 1, do: [flop], else: [flop, nil]

        error = assert_raise ArgumentError, fn -> apply(Flop, fun, args) end

        assert Exception.message(error) =~
                 "#{name} expects offset-based pagination"
      end
    end

    test "the message names the parameters that are set" do
      error =
        assert_raise ArgumentError, fn ->
          Flop.to_next_page(%Flop{first: 10, after: "abc"}, 6)
        end

      message = Exception.message(error)
      assert message =~ "first: 10"
      assert message =~ ~s(after: "abc")
      assert message =~ "Flop.set_page/2"
    end

    test "the offset functions raise when there is no limit to move by" do
      for {fun, arity, name} <- @offset_functions do
        flop = %Flop{offset: 20}
        args = if arity == 1, do: [flop], else: [flop, nil]

        error = assert_raise ArgumentError, fn -> apply(Flop, fun, args) end
        assert Exception.message(error) =~ "#{name} needs a limit"
      end
    end

    test "a Flop without pagination parameters starts at the first page" do
      assert Flop.to_next_page(%Flop{}) == %Flop{page: 2}
      assert Flop.to_next_page(%Flop{}, 6) == %Flop{page: 2}
      assert Flop.to_previous_page(%Flop{}) == %Flop{page: 1}
      assert Flop.to_previous_offset(%Flop{}) == %Flop{offset: 0}
    end

    test "to_next_page/2 does not go below the first page" do
      assert Flop.to_next_page(%Flop{page: 1}, 0) == %Flop{page: 1}
    end

    test "to_next_offset/2 does not go below the first page" do
      assert Flop.to_next_offset(%Flop{offset: 10, limit: 5}, 0) ==
               %Flop{offset: 0, limit: 5}
    end

    test "the navigation functions accept what validation produces" do
      page = Flop.validate!(%{page: 2, page_size: 10}, for: Pet)
      offset = Flop.validate!(%{limit: 10, offset: 20}, for: Pet)

      assert Flop.to_next_page(page).page == 3
      assert Flop.to_previous_page(page).page == 1
      assert Flop.to_next_offset(offset).offset == 30
      assert Flop.to_previous_offset(offset).offset == 10
    end
  end

  describe "push_order/3" do
    test "raises error if invalid directions option is passed" do
      for flop <- [%Flop{}, %Flop{order_by: [:name], order_directions: [:asc]}],
          directions <- [{:up, :down}, "up,down"] do
        assert_raise Flop.InvalidDirectionsError, fn ->
          Flop.push_order(flop, :name, directions: directions)
        end
      end
    end
  end

  describe "ordering/2" do
    defmodule CompositeKey do
      use Ecto.Schema
      use Flop.Schema

      @flop_options [
        filterable: [],
        sortable: [:name, :tenant_id]
      ]

      @primary_key false
      schema "composite_keys" do
        field :tenant_id, :integer, primary_key: true
        field :ref, :string, primary_key: true
        field :name, :string
      end
    end

    defmodule NoKey do
      use Ecto.Schema
      use Flop.Schema

      @flop_options [
        filterable: [],
        sortable: [:name]
      ]

      @primary_key false
      schema "no_keys" do
        field :name, :string
      end
    end

    test "appends every field of a composite primary key" do
      assert Flop.ordering(%Flop{order_by: [:name]}, for: CompositeKey) ==
               [asc: :name, asc: :tenant_id, asc: :ref]
    end

    test "applies the tiebreaker direction to every primary key field" do
      assert Flop.ordering(%Flop{order_by: [:name]},
               for: CompositeKey,
               tiebreaker: {:primary_key, :desc}
             ) == [asc: :name, desc: :tenant_id, desc: :ref]
    end

    test "appends only the primary key fields the order does not name" do
      assert Flop.ordering(
               %Flop{order_by: [:tenant_id], order_directions: [:desc]},
               for: CompositeKey
             ) == [desc: :tenant_id, asc: :ref]
    end

    test "appends nothing for a schema without a primary key" do
      assert Flop.ordering(%Flop{order_by: [:name]}, for: NoKey) ==
               [asc: :name]
    end

    test "appends nothing without a schema" do
      assert Flop.ordering(%Flop{order_by: [:name]}, []) == [asc: :name]
    end

    test "raises for an invalid tiebreaker passed to a query function" do
      for tiebreaker <- [:garbage, [], "asc: :id", {:primary_key, :sideways}] do
        error =
          assert_raise ArgumentError, fn ->
            Flop.ordering(%Flop{order_by: [:name]},
              for: Pet,
              tiebreaker: tiebreaker
            )
          end

        assert Exception.message(error) =~ "invalid tiebreaker"
      end
    end

    test "appends nothing with ordering disabled and no default order" do
      assert Flop.ordering(%Flop{}, for: Pet, ordering: false) == []

      assert Flop.ordering(%Flop{},
               for: Pet,
               ordering: false,
               default_order: false
             ) == []
    end

    test "appends with ordering disabled but a default order set" do
      assert Flop.ordering(%Flop{order_by: [:name]},
               for: Pet,
               ordering: false,
               default_order: %{order_by: [:name]}
             ) == [asc: :name, asc: :id]
    end
  end

  describe "get_option/3" do
    test "returns value from option list" do
      # sanity check
      default_limit = Flop.schema_option(Fruit, :default_limit)
      assert default_limit && default_limit != 40

      assert Flop.get_option(
               :default_limit,
               [default_limit: 40, backend: TestProvider, for: Fruit],
               1
             ) == 40
    end

    test "falls back to schema option" do
      # sanity check
      assert default_limit = Flop.schema_option(Fruit, :default_limit)

      assert Flop.get_option(
               :default_limit,
               [backend: TestProvider, for: Fruit],
               1
             ) == default_limit
    end

    test "falls back to backend config if schema option is not set" do
      # sanity check
      assert Flop.schema_option(Pet, :default_limit) == nil

      assert Flop.get_option(
               :default_limit,
               [backend: TestProvider, for: Pet],
               1
             ) == 35
    end

    test "falls back to backend config if :for option is not set" do
      assert Flop.get_option(:default_limit, [backend: TestProvider], 1) == 35
    end

    test "falls back to default value" do
      assert Flop.get_option(:default_limit, []) == 50
    end

    test "falls back to default value passed to function" do
      assert Flop.get_option(:some_option, [], 2) == 2
    end

    test "falls back to nil" do
      assert Flop.get_option(:some_option, []) == nil
    end

    test "resolves the filterable fields of a schema" do
      assert Flop.get_option(:filterable, for: Pet) ==
               Flop.schema_option(Pet, :filterable)
    end
  end

  describe "option levels" do
    defmodule BackendWithReplaceInvalidParams do
      use Flop, repo: Flop.Repo, replace_invalid_params: true
    end

    test "replace_invalid_params can be set on a backend module" do
      assert Flop.get_option(
               :replace_invalid_params,
               backend: BackendWithReplaceInvalidParams
             ) == true

      assert {:ok, %Flop{limit: 50}} =
               Flop.validate(%{limit: 20_000},
                 backend: BackendWithReplaceInvalidParams,
                 for: Pet
               )
    end

    test "replace_invalid_params at the call site wins over the backend" do
      assert {:error, %Meta{}} =
               Flop.validate(%{limit: 20_000},
                 backend: BackendWithReplaceInvalidParams,
                 for: Pet,
                 replace_invalid_params: false
               )
    end

    defmodule BackendWithCursorValueFunc do
      use Flop,
        repo: Flop.Repo,
        cursor_value_func: &Flop.Cursor.get_cursor_from_edge/2
    end

    test "cursor_value_func can be set on a backend module" do
      assert {cursor, _} =
               Flop.Cursor.get_cursors(
                 [{%Pet{name: "a"}, %{name: "edge"}}],
                 [:name],
                 backend: BackendWithCursorValueFunc
               )

      assert Flop.Cursor.decode!(cursor) == %{name: "edge"}
    end

    test "raises for a cursor_value_func that is not a function" do
      assert_raise Flop.InvalidConfigError, fn ->
        defmodule BackendWithBadCursorValueFunc do
          use Flop, repo: Flop.Repo, cursor_value_func: :not_a_function
        end
      end
    end

    defmodule BackendWithTiebreaker do
      use Flop, repo: Flop.Repo, tiebreaker: {:primary_key, :desc}
    end

    test "tiebreaker can be set on a backend module" do
      assert Flop.ordering(%Flop{order_by: [:name]},
               for: Pet,
               backend: BackendWithTiebreaker
             ) == [asc: :name, desc: :id]
    end

    test "raises for a tiebreaker naming fields on a backend module" do
      error =
        assert_raise Flop.InvalidConfigError, fn ->
          defmodule BackendWithFieldTiebreaker do
            use Flop, repo: Flop.Repo, tiebreaker: [desc: :name]
          end
        end

      assert Exception.message(error) =~
               "can only be set on a schema or passed to a query function"
    end

    defmodule BackendWithMaxCursorSize do
      use Flop, repo: Flop.Repo, max_cursor_size: 10
    end

    test "max_cursor_size can be set on a backend module" do
      cursor = Flop.Cursor.encode(%{name: "George"})

      assert {:error, %Meta{errors: [after: _]}} =
               Flop.validate(
                 %{first: 2, after: cursor, order_by: [:name]},
                 backend: BackendWithMaxCursorSize,
                 for: Pet
               )
    end

    defmodule BackendWithoutMaxLimit do
      use Flop, repo: Flop.Repo, max_limit: false
    end

    defmodule SchemaWithoutMaxLimit do
      use Ecto.Schema
      use Flop.Schema

      @flop_options [
        filterable: [],
        sortable: [:name],
        max_limit: false
      ]

      schema "pets" do
        field :name, :string
      end
    end

    test "max_limit can be disabled on a backend module" do
      assert Flop.get_option(:max_limit, backend: BackendWithoutMaxLimit) ==
               false

      assert {:ok, %Flop{limit: 20_000}} =
               Flop.validate(%{limit: 20_000}, backend: BackendWithoutMaxLimit)
    end

    test "max_limit can be disabled on a schema" do
      assert Flop.get_option(:max_limit, for: SchemaWithoutMaxLimit) == false

      assert {:ok, %Flop{limit: 20_000}} =
               Flop.validate(%{limit: 20_000}, for: SchemaWithoutMaxLimit)
    end

    test "raises for an option a backend module does not accept" do
      assert_raise Flop.InvalidConfigError, fn ->
        defmodule BackendWithUnknownOption do
          use Flop, repo: Flop.Repo, filterable: [:name]
        end
      end
    end
  end

  # The filters of a validated Flop struct as they would be submitted with the
  # next request.
  defp flop_params(%Flop{filters: filters}) do
    %{
      filters:
        Enum.map(filters, &%{field: &1.field, op: &1.op, value: &1.value})
    }
  end
end
