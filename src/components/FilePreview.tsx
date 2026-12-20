import { Image, Pressable, Text, View } from 'react-native';
import { openFile, type MediaFile } from '../ferry';
import { bytes } from '../utils/bytes';
import { s } from '../styles/app';

export function FilePreview({ file, disabled }: { file: MediaFile; disabled: boolean }) {
  const dot = file.name.lastIndexOf('.');
  const extension = dot > 0 ? file.name.slice(dot + 1).trim().toUpperCase() : '';
  const detail = extension ? `${bytes(file.size)} · ${extension}` : bytes(file.size);
  const uri = file.previewPath ? `file://${file.previewPath}` : undefined;
  const glyph =
    file.mediaType === 'video' ? '▶' : file.mediaType === 'image' ? '▧' : '↗';
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={`Open ${file.name}, ${detail}`}
      disabled={disabled}
      onPress={() => openFile(file.path)}
      style={({ pressed }) => [s.fileRow, pressed && s.filePressed]}
    >
      <View style={s.thumbnail}>
        {uri ? (
          <Image
            source={{ uri }}
            style={s.thumbnailImage}
            resizeMode="cover"
            accessible={false}
          />
        ) : (
          <Text style={s.fileGlyph}>{glyph}</Text>
        )}
        {file.mediaType === 'video' && uri && (
          <View style={s.playBadge}>
            <Text style={s.playGlyph}>▶</Text>
          </View>
        )}
      </View>
      <View style={s.fileDetails}>
        <Text numberOfLines={1} style={s.name}>
          {file.name}
        </Text>
        <Text style={s.detail} numberOfLines={1}>{detail}</Text>
      </View>
    </Pressable>
  );
}
