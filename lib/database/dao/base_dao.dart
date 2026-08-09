abstract interface class BaseDao<T> {
  Future<int> insert(T item);

  Future<bool> update(T item);

  Future<bool> delete(int id);

  Future<T?> getById(int id);

  Future<List<T>> getAll();
}
