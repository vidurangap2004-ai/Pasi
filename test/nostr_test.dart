import 'package:dart_nostr/dart_nostr.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('key generation and npub/nsec encoding roundtrip', () {
    final nostr = Nostr.instance;
    final kp = nostr.keys.generateKeyPair();
    expect(kp.private.length, 64);
    expect(kp.public.length, 64);
    final npub = nostr.nips.nip19.encodePublicKeyToNpub(kp.public);
    final nsec = nostr.nips.nip19.encodePrivateKeyToNsec(kp.private);
    expect(npub, startsWith('npub1'));
    expect(nsec, startsWith('nsec1'));
    expect(nostr.nips.nip19.decodeNpubKeyToPublicKey(npub), kp.public);
    expect(nostr.nips.nip19.decodeNsecKeyToPrivateKey(nsec), kp.private);
  });

  test(
    'NIP-17 gift wrap encrypt/decrypt roundtrip between identities',
    () async {
      final nostr = Nostr.instance;
      final alice = nostr.keys.generateKeyPair();
      final bob = nostr.keys.generateKeyPair();
      final aliceNip17 = NostrNip17(signer: NostrLocalKeySigner(alice));
      final bobNip17 = NostrNip17(signer: NostrLocalKeySigner(bob));
      final rumor = aliceNip17.createChatMessageRumor(
        content: 'ආයුබෝවන් Bob!',
        recipientPubkeys: [bob.public],
      );
      final wrap = await aliceNip17.wrapMessage(rumor, bob.public);
      expect(wrap.kind, 1059);
      expect(wrap.content, isNot(contains('ආයුබෝවන්')));
      final unwrapped = await bobNip17.unwrapMessage(wrap);
      expect(unwrapped.kind, 14);
      expect(unwrapped.content, 'ආයුබෝවන් Bob!');
      expect(unwrapped.pubkey, alice.public);
    },
  );
}
