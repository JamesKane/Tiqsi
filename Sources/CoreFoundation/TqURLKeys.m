/* SPDX-License-Identifier: BSD-2-Clause */
/* The keys of resource values (docs/lld/urls.md §6). */
#include <CoreFoundation/CFURL.h>
#import <Foundation/NSURL.h>

/* One constant under Foundation's name and CoreFoundation's. */
#define KEY(NAME, VALUE) NSURLResourceKey const NSURL##NAME##Key = @VALUE
#define BOTH(NAME, VALUE) KEY(NAME, VALUE); const CFStringRef kCFURL##NAME##Key = CFSTR(VALUE)
#define TYPE(NAME) NSURLFileResourceType const NSURLFileResourceType##NAME = @"NSURLFileResourceType" #NAME
#define STATUS(NAME) NSURLUbiquitousItemDownloadingStatus const NSURLUbiquitousItemDownloadingStatus##NAME = @"NSURLUbiquitousItemDownloadingStatus" #NAME
#define OLD(NAME) const CFStringRef kCFURL##NAME = CFSTR("kCFURL" #NAME)

NSString *const NSURLFileScheme = @"file";

BOTH(Name, "NSURLNameKey");
BOTH(LocalizedName, "NSURLLocalizedNameKey");
BOTH(IsRegularFile, "NSURLIsRegularFileKey");
BOTH(IsDirectory, "NSURLIsDirectoryKey");
BOTH(IsSymbolicLink, "NSURLIsSymbolicLinkKey");
BOTH(IsVolume, "NSURLIsVolumeKey");
BOTH(IsPackage, "NSURLIsPackageKey");
BOTH(IsApplication, "_NSURLIsApplicationKey");
BOTH(IsSystemImmutable, "NSURLIsSystemImmutableKey");
BOTH(IsUserImmutable, "NSURLIsUserImmutableKey");
BOTH(IsHidden, "NSURLIsHiddenKey");
BOTH(HasHiddenExtension, "NSURLHasHiddenExtensionKey");
BOTH(CreationDate, "NSURLCreationDateKey");
BOTH(ContentAccessDate, "NSURLContentAccessDateKey");
BOTH(ContentModificationDate, "NSURLContentModificationDateKey");
BOTH(AttributeModificationDate, "NSURLAttributeModificationDateKey");
BOTH(LinkCount, "NSURLLinkCountKey");
BOTH(ParentDirectoryURL, "NSURLParentDirectoryURLKey");
BOTH(VolumeURL, "NSURLVolumeURLKey");
BOTH(TypeIdentifier, "NSURLTypeIdentifierKey");
KEY(ContentType, "NSURLContentTypeKey");
BOTH(LocalizedTypeDescription, "NSURLLocalizedTypeDescriptionKey");
BOTH(LabelNumber, "NSURLLabelNumberKey");
KEY(LabelColor, "NSURLLabelColorKey"); const CFStringRef kCFURLLabelColorKey = CFSTR("kCFURLLabelColorKey");
BOTH(LocalizedLabel, "NSURLLocalizedLabelKey");
KEY(EffectiveIcon, "NSURLEffectiveIconKey"); const CFStringRef kCFURLEffectiveIconKey = CFSTR("kCFURLEffectiveIconKey");
KEY(CustomIcon, "NSURLCustomIconKey"); const CFStringRef kCFURLCustomIconKey = CFSTR("kCFURLCustomIconKey");
BOTH(FileResourceIdentifier, "NSURLFileResourceIdentifierKey");
BOTH(VolumeIdentifier, "NSURLVolumeIdentifierKey");
BOTH(PreferredIOBlockSize, "NSURLPreferredIOBlockSizeKey");
BOTH(IsReadable, "NSURLIsReadableKey");
BOTH(IsWritable, "NSURLIsWritableKey");
BOTH(IsExecutable, "NSURLIsExecutableKey");
BOTH(IsExcludedFromBackup, "NSURLIsExcludedFromBackupKey");
BOTH(TagNames, "NSURLTagNamesKey");
BOTH(Path, "_NSURLPathKey");
BOTH(CanonicalPath, "NSURLCanonicalPathKey");
BOTH(IsMountTrigger, "NSURLIsMountTriggerKey");
KEY(GenerationIdentifier, "NSURLGenerationIdentifierKey");
KEY(DocumentIdentifier, "NSURLDocumentIdentifierKey");
KEY(AddedToDirectoryDate, "NSURLAddedToDirectoryDateKey");
BOTH(QuarantineProperties, "NSURLQuarantinePropertiesKey");
BOTH(FileResourceType, "NSURLFileResourceTypeKey");
BOTH(FileSize, "NSURLFileSizeKey");
BOTH(FileAllocatedSize, "NSURLFileAllocatedSizeKey");
BOTH(TotalFileSize, "NSURLTotalFileSizeKey");
BOTH(TotalFileAllocatedSize, "NSURLTotalFileAllocatedSizeKey");
BOTH(IsAliasFile, "NSURLIsAliasFileKey");
KEY(VolumeLocalizedFormatDescription, "NSURLVolumeLocalizedFormatDescriptionKey");
BOTH(VolumeTotalCapacity, "NSURLVolumeTotalCapacityKey");
BOTH(VolumeAvailableCapacity, "NSURLVolumeAvailableCapacityKey");
KEY(VolumeResourceCount, "NSURLVolumeResourceCountKey");
BOTH(VolumeIsLocal, "NSURLVolumeIsLocalKey");
KEY(VolumeIsRemovable, "NSURLVolumeIsRemovableKey");
KEY(VolumeIsEjectable, "NSURLVolumeIsEjectableKey");
KEY(VolumeIsInternal, "NSURLVolumeIsInternalKey");
KEY(VolumeIsAutomounted, "NSURLVolumeIsAutomountedKey");
BOTH(VolumeIsReadOnly, "NSURLVolumeIsReadOnlyKey");
KEY(VolumeIsBrowsable, "NSURLVolumeIsBrowsableKey");
KEY(VolumeCreationDate, "NSURLVolumeCreationDateKey");
KEY(VolumeUUIDString, "NSURLVolumeUUIDStringKey");
BOTH(VolumeName, "NSURLVolumeNameKey");
BOTH(VolumeLocalizedName, "NSURLVolumeLocalizedNameKey");
KEY(VolumeSupportsSymbolicLinks, "NSURLVolumeSupportsSymbolicLinksKey");
KEY(VolumeSupportsHardLinks, "NSURLVolumeSupportsHardLinksKey");
KEY(VolumeSupportsRenaming, "NSURLVolumeSupportsRenamingKey");
KEY(VolumeSupportsCaseSensitiveNames, "NSURLVolumeSupportsCaseSensitiveNamesKey");
KEY(VolumeSupportsCasePreservedNames, "NSURLVolumeSupportsCasePreservedNamesKey");
KEY(IsUbiquitousItem, "NSURLIsUbiquitousItemKey");
KEY(UbiquitousItemHasUnresolvedConflicts, "NSURLUbiquitousItemHasUnresolvedConflictsKey");
KEY(UbiquitousItemIsDownloading, "NSURLUbiquitousItemIsDownloadingKey");
KEY(UbiquitousItemIsDownloaded, "NSURLUbiquitousItemIsDownloadedKey");
KEY(UbiquitousItemIsUploaded, "NSURLUbiquitousItemIsUploadedKey");
KEY(UbiquitousItemIsUploading, "NSURLUbiquitousItemIsUploadingKey");
KEY(UbiquitousItemDownloadingStatus, "NSURLUbiquitousItemDownloadingStatusKey");
KEY(UbiquitousItemDownloadingError, "NSURLUbiquitousItemDownloadingErrorKey");
KEY(UbiquitousItemUploadingError, "NSURLUbiquitousItemUploadingErrorKey");

TYPE(NamedPipe);
TYPE(CharacterSpecial);
TYPE(Directory);
TYPE(BlockSpecial);
TYPE(Regular);
TYPE(SymbolicLink);
TYPE(Socket);
TYPE(Unknown);

STATUS(NotDownloaded);
STATUS(Downloaded);
STATUS(Current);

OLD(FileExists);
OLD(FileDirectoryContents);
OLD(FileLength);
OLD(FileLastModificationTime);
OLD(FilePOSIXMode);
OLD(FileOwnerID);
