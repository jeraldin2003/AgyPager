import React, { useEffect, useMemo, useRef, useState } from 'react';
import { AppState, StatusBar } from 'react-native';
import { NotificationCenter } from './alerts/NotificationCenter';
import { MdnsLocator, SecureCredentialStore } from './native';
import { PhoneSession, type PhoneSessionState } from './protocol/PhoneSession';
import { ChatFeedScreen } from './screens/ChatFeedScreen';
import { PairingScreen } from './screens/PairingScreen';

// Replace with native HMAC module (e.g. react-native-quick-crypto) in production bundle
const fallbackHmac = async (_keyBase64: string, _message: string): Promise<string> => '';

export const App: React.FC = () => {
  const [soundEnabled, setSoundEnabled] = useState(true);
  const [isBackgrounded, setIsBackgrounded] = useState(false);
  const notifications = useRef(new NotificationCenter()).current;

  const session = useMemo(
    () =>
      new PhoneSession({
        store: SecureCredentialStore,
        mdns: MdnsLocator,
        hmacSha256: fallbackHmac,
      }),
    [],
  );

  const [sessionState, setSessionState] = useState<PhoneSessionState>(session.currentState);

  useEffect(() => {
    const sub = AppState.addEventListener('change', (next) => {
      setIsBackgrounded(next !== 'active');
    });
    const unsub = session.subscribe((next) => {
      setSessionState(next);
      void notifications.processSnapshot(next.snapshot.tasks, {
        soundEnabled,
        isBackgrounded,
      });
    });
    void session.start();
    return () => {
      sub.remove();
      unsub();
      session.stop();
    };
  }, [session, notifications, soundEnabled, isBackgrounded]);

  return (
    <>
      <StatusBar barStyle="light-content" />
      {sessionState.pairing ? (
        <ChatFeedScreen
          mode={sessionState.mode}
          tasks={sessionState.snapshot.tasks}
          lastError={sessionState.lastError}
          soundEnabled={soundEnabled}
          onToggleSound={() => setSoundEnabled((v) => !v)}
          onUnpair={() => void session.unpair()}
          onControl={(taskID, action, opts) => void session.sendControl(taskID, action, opts)}
        />
      ) : (
        <PairingScreen
          error={sessionState.lastError}
          onPair={(raw) => session.pair(raw)}
        />
      )}
    </>
  );
};

export default App;
