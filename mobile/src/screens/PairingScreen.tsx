import React, { useState } from 'react';
import { Pressable, StyleSheet, Text, TextInput, View } from 'react-native';

interface Props {
  error: string | null;
  onPair: (rawPairingJson: string) => Promise<boolean>;
}

export const PairingScreen: React.FC<Props> = ({ error, onPair }) => {
  const [pairingText, setPairingText] = useState('');
  const [busy, setBusy] = useState(false);

  const handleSubmit = async () => {
    if (!pairingText.trim() || busy) return;
    setBusy(true);
    await onPair(pairingText.trim());
    setBusy(false);
  };

  return (
    <View style={styles.container}>
      <Text style={styles.title}>AGYPAGER</Text>
      <Text style={styles.subtitle}>
        Paste the pairing JSON from your Mac or Windows Bridge to connect over LAN or Relay.
      </Text>

      <TextInput
        style={styles.input}
        value={pairingText}
        onChangeText={setPairingText}
        placeholder='{"version":1,"serviceID":"...","host":"...","port":49362,"secret":"..."}'
        placeholderTextColor="#64748B"
        multiline
        autoCapitalize="none"
        autoCorrect={false}
      />

      {error ? <Text style={styles.error}>{error}</Text> : null}

      <Pressable
        style={[styles.button, busy && styles.buttonDisabled]}
        onPress={handleSubmit}
        disabled={busy}>
        <Text style={styles.buttonText}>{busy ? 'Connecting…' : 'Connect to Bridge'}</Text>
      </Pressable>
    </View>
  );
};

const styles = StyleSheet.create({
  container: {
    flex: 1,
    backgroundColor: '#0A0D12',
    padding: 24,
    justifyContent: 'center',
  },
  title: {
    color: '#F8FAFC',
    fontSize: 24,
    fontWeight: '700',
    letterSpacing: 2,
    marginBottom: 8,
  },
  subtitle: {
    color: '#94A3B8',
    fontSize: 14,
    marginBottom: 20,
    lineHeight: 20,
  },
  input: {
    backgroundColor: '#131922',
    borderColor: '#263244',
    borderWidth: 1,
    borderRadius: 10,
    color: '#E2E8F0',
    padding: 14,
    minHeight: 110,
    fontSize: 12,
    fontFamily: 'Courier',
    marginBottom: 14,
  },
  error: {
    color: '#F87171',
    fontSize: 13,
    marginBottom: 12,
  },
  button: {
    backgroundColor: '#6366F1',
    borderRadius: 10,
    paddingVertical: 14,
    alignItems: 'center',
  },
  buttonDisabled: {
    opacity: 0.6,
  },
  buttonText: {
    color: '#FFFFFF',
    fontSize: 15,
    fontWeight: '600',
  },
});
