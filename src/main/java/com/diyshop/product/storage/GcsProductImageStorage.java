package com.diyshop.product.storage;

import com.google.cloud.storage.BlobId;
import com.google.cloud.storage.BlobInfo;
import com.google.cloud.storage.Storage;
import com.google.cloud.storage.StorageOptions;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.stereotype.Component;
import org.springframework.util.StringUtils;

import java.io.IOException;
import java.io.InputStream;
import java.util.UUID;

/**
 * Stores product images in a Google Cloud Storage bucket. Credentials come from
 * Application Default Credentials: the VM's service account on Google Cloud.
 * Product images are public catalogue content, so the bucket grants public read
 * and the display URL is the object's plain public URL; only the application's
 * service account can write or delete.
 */
@Component
@ConditionalOnProperty(name = "shop.image-storage.provider", havingValue = "gcs")
public class GcsProductImageStorage implements ProductImageStorage {

    private final Storage storage;
    private final String bucket;

    public GcsProductImageStorage(ProductImageStorageProperties properties) {
        this.bucket = properties.getGcs().getBucket();
        if (!StringUtils.hasText(bucket)) {
            throw new IllegalStateException("IMAGE_STORAGE_GCS_BUCKET is required when image storage provider is gcs");
        }
        this.storage = StorageOptions.getDefaultInstance().getService();
    }

    @Override
    public StoredProductImage store(
            InputStream content,
            long contentLength,
            String contentType,
            String fileExtension
    ) {
        String storageKey = "products/" + UUID.randomUUID() + "." + fileExtension;
        BlobInfo blobInfo = BlobInfo.newBuilder(BlobId.of(bucket, storageKey))
                .setContentType(contentType)
                .build();

        try {
            storage.createFrom(blobInfo, content);
            return new StoredProductImage(storageKey, contentType);
        } catch (IOException | RuntimeException exception) {
            throw new ProductImageStorageException("Could not store product image in Cloud Storage", exception);
        }
    }

    @Override
    public void delete(String storageKey) {
        try {
            storage.delete(BlobId.of(bucket, storageKey));
        } catch (RuntimeException exception) {
            throw new ProductImageStorageException("Could not delete product image from Cloud Storage", exception);
        }
    }

    @Override
    public String getDisplayUrl(String storageKey) {
        return "https://storage.googleapis.com/" + bucket + "/" + storageKey;
    }
}
