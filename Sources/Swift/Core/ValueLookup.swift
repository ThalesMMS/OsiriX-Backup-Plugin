import Foundation

/// Retrieves the value associated with `key` from `object`.
/// Uses Objective-C Key-Value Coding when available; otherwise falls back to Swift reflection and searches stored properties up the superclass chain.
/// - Parameters:
///   - key: The property name to look up.
///   - object: The object to search; if `nil`, the function returns `nil`.
/// - Returns: The value for `key` if found, `nil` otherwise.
func lookupValue(forKey key: String, in object: Any?) -> Any? {
    guard let object else { return nil }
    #if canImport(ObjectiveC)
    if let object = object as? NSObject,
       object.responds(to: NSSelectorFromString(key)) {
        return object.value(forKey: key)
    }
    #endif

    var mirror: Mirror? = Mirror(reflecting: object)
    while let current = mirror {
        for child in current.children where child.label == key {
            return child.value
        }
        mirror = current.superclassMirror
    }
    return nil
}

/// Retrieves the value associated with a string key from an optional object.
/// - Parameters:
///   - key: The property name to look up on `object`.
///   - object: The object to search; if `nil`, the result is `nil`.
/// - Returns: The value for `key` if found, `nil` otherwise.
func lookupValue(for key: String, in object: Any?) -> Any? {
    lookupValue(forKey: key, in: object)
}

/// Retrieves the value for `key` from `object` and returns it as `T` if the value exists and can be cast.
/// - Parameters:
///   - key: The property or key name to look up.
///   - object: The object to search; may be `nil`.
/// - Returns: The value cast to `T` if found and convertible, `nil` otherwise.
func value<T>(forKey key: String, in object: Any?) -> T? {
    lookupValue(forKey: key, in: object) as? T
}
