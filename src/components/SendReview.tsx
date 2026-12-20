import { Modal, ScrollView, Text, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { type MediaFile } from '../ferry';
import { bytes } from '../utils/bytes';
import { Button } from './Button';
import { FilePreview } from './FilePreview';
import { Reveal } from './Reveal';
import { s } from '../styles/app';

export function SendReview({
  recipient,
  files,
  busy,
  onCancel,
  onSend,
}: {
  recipient: string;
  files: MediaFile[];
  busy: boolean;
  onCancel: () => void;
  onSend: () => void;
}) {
  const totalSize = files.reduce((total, file) => total + file.size, 0);
  return (
    <Modal
      transparent
      animationType="fade"
      onRequestClose={() => {
        if (!busy) onCancel();
      }}
    >
      <SafeAreaView style={s.scrim}>
        <ScrollView contentContainerStyle={s.sheet}>
          <Reveal key={files[0]?.path}>
            <View style={s.panel}>
              <Text style={s.kicker}>REVIEW BEFORE SENDING</Text>
              <Text style={s.title}>
                {files.length} {files.length === 1 ? 'file' : 'files'}
              </Text>
              <Text style={s.detail}>To {recipient} · {bytes(totalSize)}</Text>
              {files.map(file => (
                <FilePreview key={file.path} file={file} disabled={busy} />
              ))}
              <Text style={s.detail}>
                Interrupted sends can retry automatically up to 3 times with this device, even after reopening Ferry.
              </Text>
              <Button
                label={busy ? 'Preparing…' : 'Send securely ↗'}
                tone="mint"
                disabled={busy}
                onPress={onSend}
              />
              <Button label="Cancel" disabled={busy} onPress={onCancel} />
            </View>
          </Reveal>
        </ScrollView>
      </SafeAreaView>
    </Modal>
  );
}
