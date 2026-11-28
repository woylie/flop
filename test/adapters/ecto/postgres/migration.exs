defmodule Flop.Repo.Postgres.Migration do
  use Ecto.Migration

  def change do
    execute(
      "CREATE TYPE public.distance AS (unit varchar, value float);",
      "DROP TYPE public.distance;"
    )

    create table(:owners) do
      add(:age, :integer)
      add(:email, :string)
      add(:name, :string)
      add(:tags, {:array, :string})
      add(:attributes, :map)
      add(:extra, {:map, :string})
    end

    create table(:pets) do
      add(:age, :integer)
      add(:family_name, :string)
      add(:given_name, :string)
      add(:name, :string)
      add(:owner_id, references(:owners))
      add(:species, :string)
      add(:mood, :string)
      add(:tags, {:array, :string})
    end

    create table(:farms) do
      add(:name, :string)
      add(:acreage, :integer)
      add(:tags, {:array, :string})
      add(:attributes, :map)
      add(:extra, {:map, :string})
    end

    create table(:fruits, primary_key: false) do
      add(:id, :binary_id, primary_key: true)
      add(:family, :string)
      add(:name, :string)
      add(:attributes, :map)
      add(:extra, {:map, :string})
      add(:farm_id, references(:farms))
      add(:variety, :string)
      add(:seed_count, :integer)
      add(:ripeness, :string)
      add(:tags, {:array, :string})
      add(:harvested_on, :date)
      add(:picked_at, :naive_datetime)
      add(:delivery_time, :time)
      add(:organic, :boolean)
      add(:weight, :decimal)
      add(:batch_id, :uuid)
    end

    create table(:walking_distances) do
      add(:trip, :distance)
    end

    # create pets table in other schema

    execute("CREATE SCHEMA other_schema;", "DROP SCHEMA other_schema;")

    create table(:binary_id_arrays) do
      add(:ids, {:array, :binary_id})
    end

    create table(:events) do
      add(:occurred_on, :date)
      add(:occurred_at, :naive_datetime_usec)
      add(:amount, :decimal)
    end

    create table(:pets, prefix: "other_schema") do
      add(:age, :integer)
      add(:family_name, :string)
      add(:given_name, :string)
      add(:name, :string)
      add(:owner_id, :integer)
      add(:species, :string)
      add(:mood, :string)
      add(:tags, {:array, :string})
    end
  end
end
