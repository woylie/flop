defmodule Flop.Repo.Mysql.Migration do
  use Ecto.Migration

  def change do
    create table(:owners) do
      add(:age, :integer)
      add(:email, :string)
      add(:name, :string)
      add(:tags, :json)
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
      add(:tags, :json)
    end

    create table(:farms) do
      add(:name, :string)
      add(:acreage, :integer)
      add(:tags, :json)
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
      add(:tags, :json)
      add(:harvested_on, :date)
      add(:picked_at, :naive_datetime)
      add(:delivery_time, :time)
      add(:organic, :boolean)
      add(:weight, :decimal, precision: 6, scale: 2)
      add(:batch_id, :binary_id)
    end

    execute("CREATE SCHEMA other_schema;", "DROP SCHEMA other_schema;")

    create table(:binary_id_arrays) do
      add(:ids, :json)
    end

    create table(:events) do
      add(:occurred_on, :date)
      add(:occurred_at, :naive_datetime_usec)
      add(:amount, :decimal, precision: 10, scale: 2)
    end

    create table(:pets, prefix: "other_schema") do
      add(:age, :integer)
      add(:family_name, :string)
      add(:given_name, :string)
      add(:name, :string)
      add(:owner_id, :integer)
      add(:species, :string)
      add(:mood, :string)
      add(:tags, :json)
    end
  end
end
