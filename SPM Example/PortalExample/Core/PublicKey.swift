//
//  PublicKey.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import JavaScriptCore

/// Works out the public key of a private key, to prove that an ejected key belongs to the wallet.
///
/// Only a test needs this. Never sign with it: how long it takes depends on the key. iOS has no
/// support for Ethereum's curve, and JavaScript's whole numbers of any size keep it short.
enum PublicKey {
  /// The two coordinates of an Ethereum key's public key, as 128 hex digits. The key is hex.
  static func ofEthereum(_ privateKey: String) throws -> String {
    let digits = privateKey.hasPrefix("0x") ? String(privateKey.dropFirst(2)) : privateKey
    return try answer("ofEthereum", digits)
  }

  /// The public key of an ejected Solana key, which is the wallet's address. Both are base58.
  static func ofSolana(_ privateKey: String) throws -> String {
    try answer("ofSolana", privateKey)
  }

  private static func answer(_ function: String, _ privateKey: String) throws -> String {
    guard let context = JSContext() else { throw NotAPrivateKey() }
    context.evaluateScript(script)
    let answer = context.objectForKeyedSubscript(function)?.call(withArguments: [privateKey])
    // The error of the script could show the key, so it isn't used.
    guard context.exception == nil, let answer, answer.isString else { throw NotAPrivateKey() }
    return answer.toString()
  }

  private static let script = #"""
  const mod = (a, p) => ((a % p) + p) % p
  // Fermat: a ** (p - 2) is 1 / a, when p is a prime.
  const inverse = (a, p) => {
    let result = 1n, base = mod(a, p)
    for (let e = p - 2n; e; e >>= 1n) { if (e & 1n) result = result * base % p; base = base * base % p }
    return result
  }
  // Adds a point to itself `times` times.
  const multiply = (point, times, add) => {
    let result = null
    for (let left = times; left; left >>= 1n) { if (left & 1n) result = result ? add(result, point) : point; point = add(point, point) }
    return result
  }
  const hex = (number) => number.toString(16).padStart(64, '0')

  // The curve secp256k1: y² = x³ + 7.
  function ofEthereum(key) {
    if (!/^[0-9a-f]{64}$/i.test(key)) throw 'not a key'
    const p = 2n ** 256n - 2n ** 32n - 977n
    const base = [
      0x79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798n,
      0x483ada7726a3c4655da4fbfc0e1108a8fd17b448a68554199c47d08ffb10d4b8n
    ]
    const add = ([x1, y1], [x2, y2]) => {
      const slope = x1 === x2 ? 3n * x1 * x1 * inverse(2n * y1, p) : (y2 - y1) * inverse(x2 - x1, p)
      const x = mod(slope * slope - x1 - x2, p)
      return [x, mod(slope * (x1 - x) - y1, p)]
    }
    return multiply(base, BigInt('0x' + key), add).map(hex).join('')
  }

  const letters = '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz'
  // Solana writes the bytes of a number in the opposite order.
  const swap = (number) => BigInt('0x' + hex(number).match(/../g).reverse().join(''))

  // The curve Ed25519: y² - x² = 1 + d x² y². An ejected key is the number itself, not a seed.
  function ofSolana(key) {
    if (![...key].every((letter) => letters.includes(letter)) || key.length < 32 || key.length > 44) throw 'not a key'
    const p = 2n ** 255n - 19n, d = mod(-121665n * inverse(121666n, p), p)
    const base = [
      15112221349535400772501151409588531511454012693041857206046113283949847762202n,
      46316835694926478169428394003475163141307993866256225615783033603165251855960n
    ]
    const add = ([x1, y1], [x2, y2]) => {
      const product = d * x1 * x2 % p * y1 % p * y2
      return [(x1 * y2 + x2 * y1) * inverse(1n + product, p) % p, (y1 * y2 + x1 * x2) * inverse(1n - product, p) % p]
    }
    const number = swap([...key].reduce((sum, letter) => sum * 58n + BigInt(letters.indexOf(letter)), 0n))
    const [x, y] = multiply(base, number, add)
    const bytes = swap(y | (x & 1n) << 255n)
    let text = ''
    for (let left = bytes; left; left /= 58n) text = letters[Number(left % 58n)] + text
    // A zero byte at the start is written as a 1.
    return '1'.repeat(hex(bytes).match(/^(00)*/)[0].length / 2) + text
  }
  """#
}

struct NotAPrivateKey: LocalizedError {
  var errorDescription: String? { "The SDK returned something that isn't a private key" }
}
