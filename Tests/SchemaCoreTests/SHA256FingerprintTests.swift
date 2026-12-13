import SchemaCore
import Testing

struct SHA256FingerprintTests {
    private static let vectors: [(input: String, digest: String)] = [
        ("", "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
        ("abc", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
        (
            "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq",
            "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
        ),
        (
            "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu",
            "cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1"
        ),
    ]

    // kills: a wrong initial state, round constant, rotation, or output encoding (uppercase hex, truncated, grouped)
    @Test(arguments: vectors)
    func matchesTheStandardVectors(_ input: String, _ digest: String) {
        #expect(SHA256Fingerprint.hex(input) == digest)
        #expect(SHA256Fingerprint.hex(bytes: Array(input.utf8)) == digest)
    }

    // kills: padding mistakes at the block boundaries (55 bytes fit one block, 56 force a second one, 64 is a full block)
    @Test(arguments: [
        (1, "ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb"),
        (55, "9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318"),
        (56, "b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a"),
        (63, "7d3e74a05d7db15bce4ad9ec0658ea98e3f06eeecf16b4c6fff2da457ddc2f34"),
        (64, "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb"),
        (65, "635361c48bb9eab14198e76ea8ab7f1a41685d6ad62aa9146d301d4f17eb0ae0"),
        (119, "31eba51c313a5c08226adf18d4a359cfdfd8d2e816b13f4af952f7ea6584dcfb"),
        (120, "2f3d335432c70b580af0e8e1b3674a7c020d683aa5f73aaaedfdc55af904c21c"),
        (128, "6836cf13bac400e9105071cd6af47084dfacad4e5e302c94bfed24e013afb73e"),
    ])
    func paddingBoundaries(count: Int, digest: String) {
        #expect(SHA256Fingerprint.hex(String(repeating: "a", count: count)) == digest)
    }

    // kills: a 32-bit message length or a block counter that overflows on long input
    @Test func oneMillionBytes() {
        let bytes = [UInt8](repeating: 0x61, count: 1_000_000)
        #expect(SHA256Fingerprint.hex(bytes: bytes) == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
    }

    // kills: hashing characters or UTF-16 units instead of the UTF-8 bytes (caf + e-acute, euro sign, an emoji)
    @Test func textIsHashedAsUTF8() {
        #expect(
            SHA256Fingerprint.hex("caf\u{E9}\u{20AC}\u{1F600}") == "8bf69c08bfbfdd2fc6f585905fc24cc45a81f8abd3ea0f6421da045ea42c6496"
        )
    }

    // kills: a digest that ignores the high bit of a byte (signed byte arithmetic)
    @Test func highBytesAreUnsigned() {
        #expect(SHA256Fingerprint.hex(bytes: [0xFF]) == "a8100ae6aa1940d0b663bb31cd466142ebbdbd5187131b92d93818987832eb89")
        #expect(SHA256Fingerprint.hex(bytes: [0x00]) == "6e340b9cffb37a989ca544e6bb780a2c78901d3fb33738768511a30617afa01d")
    }
}
